require 'test_helper'
require 'minitest/mock'

class TransferLocalJobTest < ActiveJob::TestCase
  # Override test.rb's AsyncAdapter so enqueueing cannot start a copy.
  def queue_adapter_for_test
    ActiveJob::QueueAdapters::TestAdapter.new
  end

  test "copy job copies a file" do
    Dir.mktmpdir do |dir|
      testfile = File.join(dir, 'test')
      destfile = File.join(dir, 'dest', 'test')
      File.write(testfile, 'this is a test file')
      FileUtils.mkpath File.dirname(destfile)

      # FIXME: from, name, to does not allow for copying tot he same
      # location/same directory but with a new name
      # so we need a NEW SOLUTION...
      # or we do "to" but "with_prefix" added if from and to are the same
      # directory
      # end
      transfer = PosixTransfer.build(action: 'cp', files: {testfile => destfile})
      transfer.perform

      assert_equal 0, transfer.exit_status, "job exited with error #{transfer.errors.full_messages}"
      assert FileUtils.compare_file(testfile, destfile), "file was not copied"
      assert_equal 100, transfer.percent
      refute transfer.cancel
    end
  end

  test 'a queued local copy can be canceled before its job starts' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      source = root.join('source').tap { |path| path.write('data') }
      destination = root.join('copy')
      transfer = PosixTransfer.build(action: 'cp', files: { source.to_s => destination.to_s })
      transfer.save

      assert transfer.cancelable?
      assert transfer.cancel
      assert transfer.cancel
      assert transfer.status.completed?
      refute transfer.cancelable?

      TransferLocalJob.perform_now(transfer)

      assert_nil transfer.started_at
      refute transfer.success?
      assert_equal ['Transfer canceled'], transfer.errors.full_messages
      refute_predicate destination, :exist?
    ensure
      Transfer.transfers.delete(transfer)
    end
  end

  test 'a cancellation request during the final removal does not mask its result' do
    Dir.mktmpdir do |dir|
      file = File.join(dir, 'file')
      File.write(file, 'data')
      transfer = PosixTransfer.build(action: 'rm', files: [file])
      remove = FileUtils.method(:remove_entry_secure)
      in_flight = lambda do |path|
        assert transfer.cancel
        remove.call(path)
      end

      FileUtils.stub(:remove_entry_secure, in_flight) { transfer.perform }

      refute File.exist?(file)
      assert transfer.success?, transfer.errors.full_messages.inspect
      refute transfer.canceled?
      refute transfer.cancel
    end
  end

  test 'a late cancellation request does not hide a failure of the last operation' do
    transfer = PosixTransfer.build(action: 'rm', files: ['/unavailable'])
    in_flight = lambda do |_path|
      assert transfer.cancel
      raise Errno::EACCES
    end
    FileUtils.stub(:remove_entry_secure, in_flight) { transfer.perform }

    refute transfer.success?
    refute transfer.canceled?
    assert_equal [:remove], transfer.errors.attribute_names
  end

  test 'a running directory copy stops at the next entry after cancellation' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      source = root.join('source').tap(&:mkpath)
      %w[first second].each { |name| source.join(name).write(name) }
      destination = root.join('copy')
      transfer = PosixTransfer.build(action: 'cp', files: { source.to_s => destination.to_s })
      started = Queue.new
      resume = Queue.new
      transfer.define_singleton_method(:update_percent) do |step|
        super(step)
        if step == 1
          started << true
          resume.pop
        end
      end

      worker = Thread.new { transfer.perform }
      Timeout.timeout(5) { started.pop }
      assert transfer.cancelable?
      assert transfer.cancel
      assert transfer.status.running?
      refute transfer.cancelable?
      resume << true
      assert worker.join(5)

      assert transfer.status.completed?
      refute transfer.success?
      assert_equal ['Transfer canceled'], transfer.errors.full_messages
      assert transfer.canceled?
      assert_equal 1, destination.children.length
    ensure
      resume << true if worker&.alive?
      worker&.join(5)
    end
  end

  test 'a vanished source reports an error and the next item still copies' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      missing = root.join('first').tap { |path| path.write('first') }
      present = root.join('second').tap { |path| path.write('second') }
      dest = root.join('dest')
      transfer = PosixTransfer.build(action: 'cp', files: {
        missing.to_s => dest.join('first').to_s, present.to_s => dest.join('second').to_s
      })
      assert transfer.valid?
      missing.unlink
      TransferLocalJob.perform_now(transfer)

      refute transfer.success?
      assert_includes transfer.errors[:copy].sole, missing.to_s
      refute_predicate dest.join('first'), :exist?
      assert_equal 'second', dest.join('second').read
    end
  end

  test 'two accepted copies cannot overwrite the same destination file' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      destination = root.join('copy')
      transfers = %w[first second].map do |name|
        source = root.join(name).tap { |path| path.write(name) }
        PosixTransfer.build(action: 'cp', files: { source.to_s => destination.to_s })
      end

      transfers.each { |transfer| assert transfer.valid? }
      transfers.each(&:perform)

      assert transfers.first.success?
      refute transfers.last.success?
      assert_match(/File exists/, transfers.last.errors.full_messages.first)
      assert_equal 'first', destination.read
    end
  end

  test 'a directory copy cannot merge into a destination created by another copy' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      destination = root.join('copy')
      transfers = %w[first second].map do |name|
        source = root.join(name).tap(&:mkpath)
        source.join(name).write(name)
        PosixTransfer.build(action: 'cp', files: { source.to_s => destination.to_s })
      end

      transfers.each { |transfer| assert transfer.valid? }
      transfers.each(&:perform)

      assert transfers.first.success?
      refute transfers.last.success?
      assert_match(/File exists/, transfers.last.errors.full_messages.first)
      assert_equal ['first'], Dir.children(destination)
    end
  end

  test 'an accepted file copy cannot replace a dangling symlink created before it runs' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      source = root.join('file').tap { |path| path.write('data') }
      destination = root.join('copy')
      transfer = PosixTransfer.build(action: 'cp', files: { source.to_s => destination.to_s })

      assert transfer.valid?
      destination.make_symlink('missing')
      transfer.perform

      refute transfer.success?
      assert_match(/File exists/, transfer.errors.full_messages.first)
      assert_equal Pathname.new('missing'), destination.readlink
      refute_predicate root.join('missing'), :exist?
    end
  end

  test 'directory copy preserves descendant names even when the source path repeats' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      source = root.join('source')
      relative = File.join('archive', source.to_s.delete_prefix('/'), 'report.txt')
      input = source.join(relative)
      input.dirname.mkpath
      input.write('data')

      [source.to_s, "#{source}/"].each_with_index do |path, index|
        destination = root.join("copy-#{index}")
        transfer = PosixTransfer.build(action: 'cp', files: { path => destination.to_s })
        transfer.perform

        assert transfer.success?, transfer.errors.full_messages.join(', ')
        assert_equal 'data', destination.join(relative).read
      end
    end
  end

  test 'copy rejects destinations inside the source, including symlinked ancestors' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      src = root.join('src')
      nested = src.join('nested').tap(&:mkpath)
      link = root.join('link').tap { |path| path.make_symlink(nested) }

      [src, nested, link].each do |parent|
        missing_parent = parent.join('missing')
        dest = missing_parent.join('copy')
        transfer = PosixTransfer.build(action: 'cp', files: { src.to_s => dest.to_s })
        transfer.expects(:copy_contains_directory?).never
        refute transfer.valid?
        assert_match(/cannot copy a directory into itself/, transfer.errors.full_messages.first)

        transfer.errors.clear
        transfer.perform

        refute transfer.success?
        assert_match(/cannot copy a directory into itself/, transfer.errors.full_messages.first)
        refute_predicate missing_parent, :exist?
      end
    end
  end

  test 'copy rejects an invalid entry in a batch and completes the other entries' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      src = root.join('src').tap(&:mkpath)
      invalid_dest = src.join('copy')
      file = root.join('file').tap { |path| path.write('data') }
      valid_dest = root.join('copy')
      files = { src.to_s => invalid_dest.to_s, file.to_s => valid_dest.to_s }
      transfer = PosixTransfer.build(action: 'cp', files: files)

      assert transfer.valid?, transfer.errors.full_messages.join(', ')
      transfer.perform

      refute transfer.success?
      assert_match(/cannot copy a directory into itself/, transfer.errors.full_messages.first)
      refute_predicate invalid_dest, :exist?
      assert_equal 'data', valid_dest.read
    end
  end

  test 'copy rejects a destination ancestor with the identity of the source or a source descendant' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      src = root.join('src')
      nested = src.join('.hidden', 'nested').tap(&:mkpath)
      mount = root.join('mount').tap(&:mkpath)
      dest = mount.join('missing', 'copy')
      real_stat = File.method(:stat)

      [src, nested].each do |aliased_dir|
        transfer = PosixTransfer.build(action: 'cp', files: { src.to_s => dest.to_s })
        aliased_stat = aliased_dir.stat
        # Simulate the directory identity exposed through a bind mount.
        stat = ->(path) { path.to_s == mount.to_s ? aliased_stat : real_stat.call(path) }
        File.stub(:stat, stat) { transfer.perform }

        refute transfer.success?
        assert_match(/cannot copy a directory into itself/, transfer.errors.full_messages.first)
        assert_empty mount.children
      end
    end
  end

  test 'copy preserves the target text of an individually copied relative directory symlink' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      target = root.join('source', 'target').tap(&:mkpath)
      target.join('one').write('one')
      target.join('two').write('two')
      src = target.parent.join('link').tap { |path| path.make_symlink('target') }
      dest_dir = root.join('real_destination', 'nested').tap(&:mkpath)
      dest_target = dest_dir.join('target').tap(&:mkpath)
      dest_alias = root.join('destination').tap { |path| path.make_symlink(dest_dir) }
      dest = dest_alias.join(src.basename)

      transfer = PosixTransfer.build(action: 'cp', files: { src.to_s => dest.to_s })
      assert transfer.valid?, transfer.errors.full_messages.join(', ')
      transfer.perform

      assert transfer.success?, transfer.errors.full_messages.join(', ')
      assert_predicate dest, :symlink?
      assert_equal src.readlink, dest.readlink
      assert_equal dest_target.realpath, dest.realpath
      assert_equal 1, transfer.steps
    end
  end

  test 'a directory symlink with trailing slashes still copies as a single link' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      target = root.join('target').tap(&:mkpath)
      target.join('first').write('data')
      target.join('second').write('more')
      link = root.join('alias')
      link.make_symlink(target)
      destination = target.join('copy')
      transfer = PosixTransfer.build(action: 'cp', files: { "#{link}//" => destination.to_s })

      assert transfer.valid?, transfer.errors.full_messages.inspect
      assert_equal 1, transfer.steps
      transfer.perform

      assert transfer.success?, transfer.errors.full_messages.inspect
      assert_predicate destination, :symlink?
      assert_equal target, destination.readlink
    end
  end

  test 'copy of a directory symlink into its target copies just the link' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      target = root.join('target').tap(&:mkpath)
      src = root.join('link').tap { |path| path.make_symlink(target) }
      dest = target.join('link')
      transfer = PosixTransfer.build(action: 'cp', files: { src.to_s => dest.to_s })

      assert transfer.valid?, transfer.errors.full_messages.join(', ')
      transfer.perform

      assert transfer.success?, transfer.errors.full_messages.join(', ')
      assert_equal [dest], target.children
      assert_equal src.readlink, dest.readlink
    end
  end

  test 'copy preserves relative links inside a copied directory' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      src = root.join('source')
      src.join('target').mkpath
      src.join('target', 'file').write('data')
      src.join('link').make_symlink('target')
      src.join('indirect').make_symlink('link/file')
      dest = root.join('destination', 'source')

      transfer = PosixTransfer.build(action: 'cp', files: { src.to_s => dest.to_s })
      transfer.perform

      assert transfer.success?, transfer.errors.full_messages.join(', ')
      assert_equal Pathname.new('target'), dest.join('link').readlink
      assert_equal dest.join('target').realpath, dest.join('link').realpath
      assert_equal Pathname.new('link/file'), dest.join('indirect').readlink
      assert_equal 'data', dest.join('indirect').read
    end
  end

  test 'copy links to the copied target when both are selected in either order' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      target = root.join('source', 'target').tap(&:mkpath)
      link = target.dirname.join('link').tap { |path| path.make_symlink('target') }

      ['link-first', 'target-first'].each do |name|
        dest = root.join(name).tap(&:mkpath)
        entries = [[link.to_s, dest.join('link').to_s], [target.to_s, dest.join('target').to_s]]
        entries.reverse! if name == 'target-first'
        transfer = PosixTransfer.build(action: 'cp', files: entries.to_h)
        transfer.perform

        assert transfer.success?, transfer.errors.full_messages.join(', ')
        assert_equal dest.join('target').realpath, dest.join('link').realpath
      end
    end
  end

  test 'copy preserves links to a parent or sibling and retains trailing slashes' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      src = root.join('source', 'tree').tap(&:mkpath)
      src.dirname.join('common').mkpath
      dest = root.join('destination', 'tree')
      common = dest.dirname.join('common').tap(&:mkpath)
      src.join('file').write('data')
      links = { 'up' => '..', 'sibling' => '../common', 'dangling' => 'missing', 'slash' => 'file/' }
      links.each { |name, target| src.join(name).make_symlink(target) }

      transfer = PosixTransfer.build(action: 'cp', files: { src.to_s => dest.to_s })
      transfer.perform

      assert transfer.success?, transfer.errors.full_messages.join(', ')
      links.each { |name, target| assert_equal target, dest.join(name).readlink.to_s }
      assert_equal dest.dirname.realpath, dest.join('up').realpath
      assert_equal common.realpath, dest.join('sibling').realpath
      refute_predicate dest.join('slash'), :exist?
    end
  end

  test 'copy or move reports a conflict when a dangling symlink occupies the destination' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      file = root.join('file').tap { |path| path.write('data') }
      dest = root.join('link').tap { |path| path.make_symlink('missing') }

      %w[cp mv].each do |action|
        transfer = PosixTransfer.build(action: action, files: { file.to_s => dest.to_s })
        refute transfer.valid?
        assert_includes transfer.errors[:files], "these files already exist: #{dest}"
      end
    end
  end

  # TODO:
  # server side needs to support copying into the SAME directory with a different name
  # test "copy supports copying to same directory with different name" do
  #   Dir.mktmpdir do |dir|
  #
  #     Dir.chdir(dir) do
  #       FileUtils.mkdir_p 'foo/bar'
  #       FileUtils.touch ['foo/foo.txt', 'foo/bar/bar.txt']
  #     end
  #
  #     testfile = File.join(dir, 'foo')
  #     destfile = File.join(dir, 'dest')
  #
  #     transfer = PosixTransfer.build(action: 'cp', files: {testfile => destfile})
  #     transfer.perform
  #
  #     assert transfer.stderr.empty?, "copy should have resulted in no errors but had stderr: #{transfer.stderr}"
  #     assert_equal 0, transfer.exit_status, "job exited with error #{transfer.stderr}"
  #   end
  # end

  test "copy job reports errors during copy" do
    Dir.mktmpdir do |dir|
      begin
        Dir.chdir(dir) do
          FileUtils.mkdir_p ['foo/bar', 'dest']
          FileUtils.touch ['foo/foo.txt', 'foo/bar/bar.txt']
          FileUtils.chmod 0000, 'foo/bar'
        end

        testfile = File.join(dir, 'foo')
        destfile = File.join(dir, 'dest/foo')

        transfer = PosixTransfer.build(action: 'cp', files: {testfile => destfile})
        transfer.perform

        assert_equal 1, transfer.exit_status, "job exited with error #{transfer.errors.full_messages}"
        refute transfer.success?
        assert_equal 1, transfer.errors.count

        err_message = transfer.errors.full_messages[0]

        assert_equal("Copy Permission denied @ rb_dir_s_empty_p - #{dir}/foo/bar", err_message)
      ensure
        FileUtils.chmod 0755, File.join(dir, 'foo/bar')

        # HACK:
        # even after changing the directory permissions back, Dir.mktmpdir block
        # is still not removing the directory
        #
        #     Errno::ENOTEMPTY: Directory not empty @ dir_s_rmdir - /tmp/d20210414-82646-osj7pv
        #
        # per definition, the block form is supposed to remove the directory
        # but since it doesn't here we do it
        FileUtils.rm_rf File.join(dir, 'foo')
        FileUtils.rm_rf File.join(dir, 'dest')
      end
    end
  end

  test "job queues in queued state" do
    Dir.mktmpdir do |dir|
      testfile = File.join(dir, 'test')
      destfile = File.join(dir, 'dest', 'test')
      File.write(testfile, 'this is a test file')
      FileUtils.mkpath File.dirname(destfile)

      transfer = PosixTransfer.build(action: 'cp', files: {testfile => destfile})
      transfer.save
      assert_enqueued_with(job: TransferLocalJob, args: [transfer]) do
        assert_not_nil TransferLocalJob.perform_later(transfer).job_id
      end
      assert transfer.status.queued?
    end
  ensure
    Transfer.transfers.clear
  end


  def worst_case_update_calls(src_paths)
    # This method computes the maximum number of update calls from the copy
    # in the next test. There is guaranteed to be a call for each file and
    # empty directory, but depending on filesystem order the number of mkdir_p
    # calls can vary. This method assumes that every directory with a file child
    # gets mkdir_p called on the file child before it gets called on a subdirectory,
    # giving us an upper bound on how many calls we should expect.

    files = 0
    empty_dirs = 0
    dirs_with_direct_children = Set.new

    walk = ->(path) {
      path = Pathname.new(path)
      if path.file? || path.symlink?
        files += 1
      elsif path.directory?
        if path.children.empty?
          empty_dirs += 1
        else
          dirs_with_direct_children.add(path) if path.children.any? { |c| c.file? || c.symlink? }
          path.children.each { |c| walk.call(c) }
        end
      end
    }

    src_paths.each { |sp| walk.call(sp) }
    files + empty_dirs + dirs_with_direct_children.size
  end


  # FIXME: need to change this interface to something simpler
  # and then use validations to limit the scope
  test "copy updates progress once per item copied" do
    Dir.mktmpdir do |dir|
      src_paths = Rails.root.join('app').children
      destdir = File.join(dir, 'dest').tap { |path| FileUtils.mkpath(path.to_s) }
      dest_paths = src_paths.map { |path| "#{dir}/dest/#{File.basename(path)}" }
      input = src_paths.zip(dest_paths).to_h


      # this tests the number of calls to update_progress
      # note: progress.percent is not called because this mocks the method
      num_paths = src_paths.map do |path|
        Dir["#{path}/**/*"].length
      end.sum

      transfer = PosixTransfer.build(action: 'cp', files: input)
      assert_equal(num_paths, transfer.steps)
      # The difference here depends on the file traversal order, since some mkdir_p 
      # calls create more paths than others. See worst_case_update_calls for more info
      transfer.expects(:percent=).times(num_paths..worst_case_update_calls(src_paths))

      transfer.perform

      assert_equal 0, transfer.exit_status, "job exited with error #{transfer.stderr}"
      assert_equal '', `diff -r #{destdir} #{Rails.root.join('app')}`.strip
    end
  end

  test 'copy progress stays within 100 percent when the count omits hidden files' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      source = root.join('source').tap(&:mkdir)
      destination = root.join('copy')
      source.join('visible').write('data')
      source.join('.hidden').write('more')
      transfer = PosixTransfer.build(action: 'cp', files: { source.to_s => destination.to_s })
      progress = []
      transfer.define_singleton_method(:percent=) { |value| progress << value }

      transfer.perform

      assert transfer.success?, transfer.errors.full_messages.inspect
      assert_equal 'more', destination.join('.hidden').read
      refute_empty progress
      assert progress.all? { |value| value.between?(0, 100) }, progress.inspect
    end
  end

  # lots of things are covered in test/system/files_test.rb
  # As system tests, they rely on the UI which doesn't show things
  # outside the allowlist. So these tests are here just in case someone
  # is able to bypass the UI (using javascript/curl or similar)
  test 'will not copy symlinks that point outside of allowlist' do
    Dir.mktmpdir do |dir|
      with_modified_env({ OOD_ALLOWLIST_PATH: dir }) do
        FileUtils.mkdir_p(["#{dir}/src", "#{dir}/dest"])
        `cd #{dir}/src; ln -s /etc`
        input = { "#{dir}/src/etc/passwd" => "#{dir}/dest" }

        transfer = PosixTransfer.build(action: 'cp', files: input)
        transfer.perform
        sleep 3 # give it a second to copy

        dest = Pathname.new("#{dir}/dest")
        assert(dest.empty?, "#{dest} is not empty, contains #{dest.children}")
        assert_equal(1, transfer.exit_status, "job exited with error #{transfer.errors.full_messages}")
        refute(transfer.success?)
        assert_equal(1, transfer.errors.count)

        actual = transfer.errors.full_messages[0]
        expected = 'Copy /etc/passwd does not have an ancestor directory specified in ALLOWLIST_PATH'

        assert_equal(expected, actual)
      end
    end
  end

  ################################################################################################
  # TODO: testing mv becomes difficult without clever mocking
  # would have to mock the object returned by File.stat(path1) and File.stat(path2)
  # so that /tmp is treated as the same OR /tmp is treated as different
  #
  #
  # irb(main):001:0> File.stat '.'
  # => #<File::Stat dev=0x67, ino=97, mode=040755, nlink=173, uid=10851, gid=5515, rdev=0x0, size=36864, blksize=32768, blocks=80, atime=2020-12-29 21:34:06 -0500, mtime=2020-12-29 19:25:26 -0500, ctime=2020-12-29 19:25:26 -0500>
  # irb(main):002:0> File.stat '/tmp'
  # => #<File::Stat dev=0xfd04, ino=64, mode=041777, nlink=143, uid=0, gid=0, rdev=0x0, size=73728, blksize=4096, blocks=128, atime=2020-12-29 14:40:14 -0500, mtime=2020-12-29 21:41:32 -0500, ctime=2020-12-29 21:41:32 -0500>
  #
  # on Owens /tmp and $HOME are different devices
  # on my laptop (and many others) and a docker image /tmp and $HOME are the same device
  #
  # rsync is an alt consideration
  ################################################################################################

  # test "mv updates progress one time if on same device" do
  # end

  # test "queued job updates progress" do
  # end
end
