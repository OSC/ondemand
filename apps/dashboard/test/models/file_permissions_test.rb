# frozen_string_literal: true

require 'test_helper'

class FilePermissionsTest < ActiveSupport::TestCase
  test 'openable? is true for a readable file within the size limit' do
    Dir.mktmpdir do |dir|
      file = File.join(dir, 'open.txt').tap { |path| File.write(path, 'hello') }
      posix = PosixFile.new(file)

      assert posix.openable?
      assert posix.openable!
    end
  end

  test 'openable? is false when downloads are disabled' do
    Dir.mktmpdir do |dir|
      file = File.join(dir, 'open.txt').tap { |path| FileUtils.touch(path) }
      Configuration.stubs(:download_enabled?).returns(false)
      posix = PosixFile.new(file)

      refute posix.openable?
      assert_raises(StandardError) { posix.openable! }
    end
  end

  test 'openable? is false for directories' do
    Dir.mktmpdir do |dir|
      refute PosixFile.new(dir).openable?
    end
  end

  test 'openable? is false for unreadable files' do
    Dir.mktmpdir do |dir|
      file = File.join(dir, 'secret.txt').tap { |path| FileUtils.touch(path) }
      FileUtils.chmod(0o0333, file)

      refute PosixFile.new(file).openable?
    end
  end

  test 'openable! raises when the file exceeds the download size limit' do
    Dir.mktmpdir do |dir|
      file = File.join(dir, 'big.txt').tap { |path| FileUtils.touch(path) }
      Pathname.any_instance.stubs(:lstat).returns(OpenStruct.new(size: Configuration.download_file_max + 1, symlink?: false))
      posix = PosixFile.new(file)

      refute posix.openable?
      error = assert_raises(StandardError) { posix.openable! }
      assert_equal I18n.t('dashboard.files_file_too_large', download_file_size_limit: Configuration.download_file_max), error.message
    end
  end

  test 'openable? is false for paths outside the allowlist' do
    Dir.mktmpdir do |dir|
      with_modified_env({ OOD_ALLOWLIST_PATH: "#{dir}/allowed" }) do
        FileUtils.mkdir_p("#{dir}/allowed")
        FileUtils.mkdir_p("#{dir}/blocked")
        file = File.join(dir, 'blocked', 'file.txt').tap { |path| FileUtils.touch(path) }

        refute PosixFile.new(file).openable?
      end
    end
  end

  test 'editable? is true for a writable file within the editor limit' do
    Dir.mktmpdir do |dir|
      file = File.join(dir, 'edit.txt').tap { |path| File.write(path, 'edit me') }
      posix = PosixFile.new(file)

      assert posix.editable?
      assert posix.editable!
    end
  end

  test 'editable? is false for read-only files' do
    Dir.mktmpdir do |dir|
      file = File.join(dir, 'readonly.txt').tap { |path| FileUtils.touch(path) }
      FileUtils.chmod(0o0444, file)

      refute PosixFile.new(file).editable?
    end
  end

  test 'editable? is false when downloads are disabled' do
    Dir.mktmpdir do |dir|
      file = File.join(dir, 'edit.txt').tap { |path| File.write(path, 'edit me') }
      Configuration.stubs(:download_enabled?).returns(false)

      refute PosixFile.new(file).editable?
    end
  end

  test 'editable! raises when the file exceeds the editor size limit' do
    Dir.mktmpdir do |dir|
      file = File.join(dir, 'too_big.txt').tap { |path| FileUtils.touch(path) }
      editor_max = [Configuration.file_editor_max_size, Configuration.download_file_max].min
      Pathname.any_instance.stubs(:lstat).returns(OpenStruct.new(size: editor_max + 1, symlink?: false))
      posix = PosixFile.new(file)

      refute posix.editable?
      error = assert_raises(StandardError) { posix.editable! }
      assert_match(/exceeds editor limit/, error.message)
    end
  end

  test 'directory_accessible? is true for a readable and executable directory' do
    Dir.mktmpdir do |dir|
      assert PosixFile.new(dir).directory_accessible?
    end
  end

  test 'directory_accessible? is false for files' do
    Dir.mktmpdir do |dir|
      file = File.join(dir, 'file.txt').tap { |path| FileUtils.touch(path) }

      refute PosixFile.new(file).directory_accessible?
    end
  end

  test 'directory_accessible? is false for an unreadable directory' do
    Dir.mktmpdir do |dir|
      FileUtils.chmod(0o0333, dir)

      refute PosixFile.new(dir).directory_accessible?
    ensure
      FileUtils.chmod(0o0755, dir)
    end
  end

  test 'directory_accessible? is false for directories outside the allowlist' do
    Dir.mktmpdir do |dir|
      with_modified_env({ OOD_ALLOWLIST_PATH: "#{dir}/allowed" }) do
        FileUtils.mkdir_p("#{dir}/allowed")
        blocked = File.join(dir, 'blocked').tap { |path| FileUtils.mkdir_p(path) }

        refute PosixFile.new(blocked).directory_accessible?
        assert PosixFile.new("#{dir}/allowed").directory_accessible?
      end
    end
  end

  test 'downloadable? is false for special files that are neither files nor directories' do
    Dir.mktmpdir do |dir|
      fifo = "#{dir}/test.fifo"
      `mkfifo #{fifo}`

      refute PosixFile.new(fifo).downloadable?
    end
  end

  test 'downloadable? is false for files that cannot be opened' do
    Dir.mktmpdir do |dir|
      file = File.join(dir, 'big.txt').tap { |path| FileUtils.touch(path) }
      Pathname.any_instance.stubs(:lstat).returns(OpenStruct.new(size: Configuration.download_file_max + 1, symlink?: false))

      refute PosixFile.new(file).downloadable?
    end
  end

  test 'downloadable? is true for readable directories when downloads are enabled' do
    Dir.mktmpdir do |dir|
      posix = PosixFile.new(dir)

      assert posix.downloadable?
      assert posix.downloadable!
    end
  end

  test 'PosixFile#to_h exposes editable using FilePermissions' do
    Dir.mktmpdir do |dir|
      writable = File.join(dir, 'writable.txt').tap { |path| FileUtils.touch(path) }
      readonly = File.join(dir, 'readonly.txt').tap { |path| FileUtils.touch(path) }
      FileUtils.chmod(0o0444, readonly)

      assert PosixFile.new(writable).to_h[:editable]
      refute PosixFile.new(readonly).to_h[:editable]
    end
  end

  test 'PosixFile#to_h marks fifos as not downloadable' do
    Dir.mktmpdir do |dir|
      fifo = "#{dir}/test.fifo"
      `mkfifo #{fifo}`

      refute PosixFile.new(fifo).to_h[:downloadable]
    end
  end

  test 'listing helpers share editor and download limits for remote entries' do
    editor_max = [Configuration.file_editor_max_size, Configuration.download_file_max].min
    dir_entry = RemoteFile.new('dir', 'remote', directory: true, size: nil)
    ok_file = RemoteFile.new('ok.txt', 'remote', directory: false, size: Configuration.download_file_max)
    big_file = RemoteFile.new('big.txt', 'remote', directory: false, size: Configuration.download_file_max + 1)
    editable_file = RemoteFile.new('edit.txt', 'remote', directory: false, size: editor_max)
    too_big_edit = RemoteFile.new('big_edit.txt', 'remote', directory: false, size: editor_max + 1)

    assert dir_entry.listing_downloadable?
    assert ok_file.listing_downloadable?
    refute big_file.listing_downloadable?

    assert editable_file.listing_editable?
    refute too_big_edit.listing_editable?
    refute dir_entry.listing_editable?

    Configuration.stubs(:download_enabled?).returns(false)
    refute ok_file.listing_editable?
  end

  test 'PosixFile includes FilePermissions instance methods' do
    Dir.mktmpdir do |dir|
      file = File.join(dir, 'included.txt').tap { |path| File.write(path, 'ok') }
      posix = PosixFile.new(file)

      assert posix.openable?
      assert posix.editable?
      assert posix.downloadable?
    end
  end
end
