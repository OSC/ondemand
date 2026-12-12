# frozen_string_literal: true

require 'test_helper'

class FilesControllerTest < ActionController::TestCase
  def setup
    Configuration.stubs(:remote_files_enabled?).returns(true)
    @date1 = 2.months.ago.to_i.to_s
    @date2 = 2.weeks.ago.to_i.to_s
    @date3 = 2.days.ago.to_i.to_s
    @date4 = 2.hours.ago.to_i.to_s
    @files = [
      { id: 'abcd1234', name: 'file1', size: 8_166_357, directory: false, date: @date2, owner: 'msmith', mode: 33_188 },
      { id: 'bcde2345', name: 'dir2', size: nil, directory: true, date: @date4, owner: 'dtenant', mode: 16_877 },
      { id: 'cdef3456', name: 'file2', size: 816, directory: false, date: @date3, owner: 'tbaker', mode: 33_188 },
      { id: 'defg4567', name: 'dir1', size: nil, directory: true, date: @date1, owner: 'pcapaldi', mode: 16_877 }
    ]
  end

  test 'directory JSON exposes a dangling link without target URLs' do
    Dir.mktmpdir do |dir|
      File.symlink('missing', File.join(dir, 'link'))

      get :fs, params: { fs: 'fs', filepath: dir }, format: :json

      assert_response :success
      entry = JSON.parse(response.body).fetch('files').sole
      assert_equal 'link', entry.fetch('name')
      assert entry.fetch('dangling_symlink')
      assert_empty entry.slice('url', 'download_url', 'edit_url')
    end
  end

  test 'unresolvable symlink targets do not suppress other directory entries' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'visible'), 'data')
      File.symlink('missing', File.join(dir, 'broken'))
      File.symlink('x' * 260, File.join(dir, 'long-component'))
      File.symlink("invalid-\xff".b, File.join(dir, 'invalid-encoding'))

      get :fs, params: { fs: 'fs', filepath: dir }, format: :json

      assert_response :success
      data = JSON.parse(response.body)
      refute data.key?('error_message')
      assert_equal %w[broken visible], data.fetch('files').pluck('name')
      assert data.fetch('files').first.fetch('dangling_symlink')
    end
  end

  test 'a symlink target disappearing during a listing leaves its siblings visible' do
    Dir.mktmpdir do |dir|
      target = File.join(dir, 'target')
      link = File.join(dir, 'link')
      File.write(target, 'data')
      File.write(File.join(dir, 'visible'), 'keep')
      File.symlink('target', link)
      PosixFile.any_instance.stubs(:realpath).raises(Errno::ENOENT, link)

      get :fs, params: { fs: 'fs', filepath: dir }, format: :json

      assert_response :success
      data = JSON.parse(response.body)
      refute data.key?('error_message')
      assert_equal %w[target visible], data.fetch('files').pluck('name')
    end
  end

  test 'empty path is parsed' do
    @controller.send(:parse_path, '', 'fs')
    path = @controller.instance_variable_get(:@path)
    assert_kind_of PosixFile, path
    assert_equal '/', path.to_s
    assert_equal 'fs', @controller.instance_variable_get(:@filesystem)
  end

  test 'root path is parsed' do
    @controller.send(:parse_path, '/', 'fs')
    path = @controller.instance_variable_get(:@path)
    assert_kind_of PosixFile, path
    assert_equal '/', path.to_s
    assert_equal 'fs', @controller.instance_variable_get(:@filesystem)
  end

  test 'posix path is parsed' do
    @controller.send(:parse_path, '/foo/bar/file.txt', 'fs')
    path = @controller.instance_variable_get(:@path)
    assert_kind_of PosixFile, path
    assert_equal '/foo/bar/file.txt', path.to_s
    assert_equal 'fs', @controller.instance_variable_get(:@filesystem)
  end

  test 'posix path without slash is parsed' do
    @controller.send(:parse_path, 'foo/bar', 'fs')
    @controller.stubs(:params).returns({ :filepath => '' })
    path = @controller.instance_variable_get(:@path)
    assert_kind_of PosixFile, path
    assert_equal '/foo/bar', path.to_s
    assert_equal 'fs', @controller.instance_variable_get(:@filesystem)
  end

  test 'empty remote path is parsed' do
    @controller.send(:parse_path, '', 'myremote')
    path = @controller.instance_variable_get(:@path)
    assert_kind_of RemoteFile, path
    assert_equal '/', path.path.to_s
    assert_equal 'myremote', path.remote
    assert_equal 'myremote', @controller.instance_variable_get(:@filesystem)
  end

  test 'root remote path is parsed' do
    @controller.send(:parse_path, '/', 'myremote')
    path = @controller.instance_variable_get(:@path)
    assert_kind_of RemoteFile, path
    assert_equal '/', path.path.to_s
    assert_equal 'myremote', path.remote
    assert_equal 'myremote', @controller.instance_variable_get(:@filesystem)
  end

  test 'remote path is parsed' do
    @controller.send(:parse_path, '/foo/bar/file.txt', 'myremote')
    path = @controller.instance_variable_get(:@path)
    assert_kind_of RemoteFile, path
    assert_equal '/foo/bar/file.txt', path.path.to_s
    assert_equal 'myremote', path.remote
    assert_equal 'myremote', @controller.instance_variable_get(:@filesystem)
  end

  # https://rclone.org/docs/#valid-remote-names
  test 'remote path supports valid rclone remote names' do
    @controller.send(:parse_path, '/foo/bar', 'my_REMOTE 1.2-')
    path = @controller.instance_variable_get(:@path)
    assert_kind_of RemoteFile, path
    assert_equal '/foo/bar', path.path.to_s
    assert_equal 'my_REMOTE 1.2-', path.remote
    assert_equal 'my_REMOTE 1.2-', @controller.instance_variable_get(:@filesystem)
  end

  # FIXME: decide expected behaviour

  # Tests for files_controller#normalized_path
  test 'normalized_path with empty path' do
    path = @controller.send(:normalized_path, '')
    assert_equal '/', path.to_s
  end

  test 'normalized_path with root path' do
    path = @controller.send(:normalized_path, '/')
    assert_equal '/', path.to_s
  end

  test 'normalized_path with posix path' do
    path = @controller.send(:normalized_path, '/foo/bar/file.txt')
    assert_equal '/foo/bar/file.txt', path.to_s
  end

  test 'normalized_path with posix path without slash' do
    path = @controller.send(:normalized_path, 'foo/bar')
    assert_equal '/foo/bar', path.to_s
  end

  # Tests for DirectoryUtilsConcern#validate_path!
  test 'validate_path! raises error when remote_type is nil' do
    @controller.stubs(:posix_file?).returns(false)
    remote_path = mock('RemoteFile')
    remote_path.stubs(:remote_type).returns(nil)
    remote_path.stubs(:remote).returns('nonexistent_remote')
    @controller.instance_variable_set(:@path, remote_path)

    error = assert_raises(StandardError) { @controller.send(:validate_path!) }
    assert_equal 'Remote nonexistent_remote does not exist', error.message
  end

  test 'validate_path! raises error when allowlist_paths is present and remote_type is local' do
    @controller.stubs(:posix_file?).returns(false)
    remote_path = mock('RemoteFile')
    remote_path.stubs(:remote_type).returns('local')
    @controller.instance_variable_set(:@path, remote_path)
    Configuration.stubs(:allowlist_paths).returns(['/some/path'])

    error = assert_raises(StandardError) { @controller.send(:validate_path!) }
    assert_equal 'Remotes of type local are not allowed due to ALLOWLIST_PATH', error.message
  end

  test 'validate_path! raises error when allowlist_paths is present and remote_type is alias' do
    @controller.stubs(:posix_file?).returns(false)
    remote_path = mock('RemoteFile')
    remote_path.stubs(:remote_type).returns('alias')
    @controller.instance_variable_set(:@path, remote_path)
    Configuration.stubs(:allowlist_paths).returns(['/some/path'])

    error = assert_raises(StandardError) { @controller.send(:validate_path!) }
    assert_equal 'Remotes of type alias are not allowed due to ALLOWLIST_PATH', error.message
  end

  test 'validate_path! passes when allowlist_paths is not present and remote_type is acceptable' do
    @controller.stubs(:posix_file?).returns(false)
    remote_path = mock('RemoteFile')
    remote_path.stubs(:remote_type).returns('sshfs')
    @controller.instance_variable_set(:@path, remote_path)
    Configuration.stubs(:allowlist_paths).returns([])

    assert_nothing_raised { @controller.send(:validate_path!) }
  end

  # Tests for DirectoryUtilsConcern#posix_file?
  test 'posix_file? returns true when @path is a PosixFile' do
    path = PosixFile.new('/some/path')
    @controller.instance_variable_set(:@path, path)
    assert @controller.send(:posix_file?)
  end

  test 'posix_file? returns false when @path is a RemoteFile' do
    path = RemoteFile.new('/some/path', 'remote_fs')
    @controller.instance_variable_set(:@path, path)
    refute @controller.send(:posix_file?)
  end

  # Tests for files_controller#json_request?
  # Regression test for #5447: a request with no Accept header must not
  # crash FilesController#fs with NoMethodError on nil.split.
  test 'json_request? returns false when Accept header is missing' do
    @request.env.delete('HTTP_ACCEPT')
    refute @controller.send(:json_request?)
  end

  test 'json_request? returns truthy when Accept includes application/json' do
    @request.env['HTTP_ACCEPT'] = 'text/html,application/json'
    assert @controller.send(:json_request?)
  end

  test 'json_request? returns falsy when Accept does not include application/json' do
    @request.env['HTTP_ACCEPT'] = 'text/html'
    refute @controller.send(:json_request?)
  end

  # Tests for files_controller#rescue_action redirects
  test 'error redirects back to the referer' do
    FilesController.any_instance.stubs(:validate_path!).raises(StandardError, 'boom')
    referer = "http://test.host#{files_path(Dir.home)}"
    @request.env['HTTP_REFERER'] = referer
    get :fs, params: { fs: 'fs', filepath: '/nonexistent' }
    assert_redirected_to(referer)
    assert_equal 'boom', flash[:alert]
  end

  test 'error without a referer redirects to home' do
    FilesController.any_instance.stubs(:validate_path!).raises(StandardError, 'boom')
    get :fs, params: { fs: 'fs', filepath: '/' }
    assert_redirected_to(files_path(Dir.home))
  end

  test 'error at home without a referer redirects to dashboard instead of looping' do
    FilesController.any_instance.stubs(:validate_path!).raises(StandardError, 'boom')
    get :fs, params: { fs: 'fs', filepath: Dir.home }
    assert_redirected_to(root_path)
  end

  test 'error ignores a referer that is the failing page itself' do
    FilesController.any_instance.stubs(:validate_path!).raises(StandardError, 'boom')
    @request.env['HTTP_REFERER'] = "http://test.host#{files_path(Dir.home)}"
    get :fs, params: { fs: 'fs', filepath: Dir.home }
    assert_redirected_to(root_path)
  end
end
