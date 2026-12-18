require 'test_helper'
require 'minitest/mock'

class TransferLocalJobTest < ActiveJob::TestCase
  # Override test.rb's AsyncAdapter so enqueueing cannot start a copy.
  def queue_adapter_for_test
    ActiveJob::QueueAdapters::TestAdapter.new
  end

  test 'a move cannot overwrite or enter a destination claimed after validation' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      source = root.join('source').tap { |path| path.write('original') }
      destination = root.join('target')
      [-> { destination.write('winner') }, -> { destination.mkdir }, -> { destination.make_symlink('missing') }].each do |claim|
        transfer = PosixTransfer.build(action: 'mv', files: { source.to_s => destination.to_s })
        assert transfer.valid?, transfer.errors.full_messages.inspect
        claim.call
        before = destination.lstat.ino
        transfer.perform
        refute transfer.success?
        assert_equal 'original', source.read
        assert_equal before, destination.lstat.ino
        assert_equal 'winner', destination.read if destination.file?
        assert_empty destination.children if destination.directory?
        FileUtils.remove_entry(destination)
      end
    end
  end

  test 'a cross-device collision leaves both entries intact and removes staging' do
    Dir.mktmpdir do |dir|
      source = File.join(dir, 'source')
      destination = File.join(dir, 'target')
      File.write(source, 'original')
      File.write(destination, 'winner')
      assert_raises(Errno::EEXIST) { LocalMove.send(:move_across_devices, source, destination) }
      assert_equal 'original', File.read(source)
      assert_equal 'winner', File.read(destination)
      assert_equal %w[source target], Dir.children(dir).sort
    end
  end

  test 'a cross-device move leaves a replacement at the original name intact' do
    Dir.mktmpdir do |dir|
      source = File.join(dir, 'source')
      destination = File.join(dir, 'target')
      File.write(source, 'original')
      copy = FileUtils.method(:copy_entry)
      replace = lambda do |*args|
        copy.call(*args)
        replacement = File.join(dir, 'replacement')
        File.write(replacement, 'replacement')
        File.rename(replacement, source)
      end

      FileUtils.stub(:copy_entry, replace) do
        LocalMove.send(:move_across_devices, source, destination)
      end

      assert_equal 'replacement', File.read(source)
      assert_equal 'original', File.read(destination)
      assert_equal %w[source target], Dir.children(dir).sort
    end
  end

  test 'failed cross-device rollback preserves the original and reports its location' do
    Dir.mktmpdir do |dir|
      source = File.join(dir, 'source')
      destination = File.join(dir, 'target')
      File.write(source, 'original')
      fail_copy = lambda do |*args|
        replacement = File.join(dir, 'replacement')
        File.write(replacement, 'replacement')
        File.rename(replacement, source)
        raise Errno::ENOSPC
      end

      error = assert_raises(IOError) do
        FileUtils.stub(:copy_entry, fail_copy) do
          LocalMove.send(:move_across_devices, source, destination)
        end
      end

      recovery = Dir.glob(File.join(dir, '.ood-move-source-*', 'entry')).fetch(0)
      assert_includes error.message, recovery
      assert_equal 'original', File.read(recovery)
      assert_equal 'replacement', File.read(source)
      refute File.exist?(destination)
    end
  end

  test 'a move to another filesystem publishes the directory and removes the claimed source' do
    Dir.mktmpdir do |dir|
      skip 'requires a second writable filesystem' unless File.directory?('/dev/shm') &&
        File.writable?('/dev/shm') && File.stat('/dev/shm').dev != File.stat(dir).dev

      Dir.mktmpdir('ood-test-', '/dev/shm') do |target|
        source = Pathname.new(dir).join('source').tap(&:mkdir)
        source.join('file').write('original')
        destination = Pathname.new(target).join('destination')
        LocalMove.call(source.to_s, destination.to_s)
        assert_equal 'original', destination.join('file').read
        assert_empty Dir.children(dir)
        assert_equal ['destination'], Dir.children(target)
      end
    end
  end

  test 'an uncontested local move preserves the inode' do
    Dir.mktmpdir do |dir|
      source = File.join(dir, 'source')
      destination = File.join(dir, 'target')
      File.write(source, 'original')
      inode = File.stat(source).ino
      LocalMove.call(source, destination)
      refute File.exist?(source)
      assert_equal inode, File.stat(destination).ino
    end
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
