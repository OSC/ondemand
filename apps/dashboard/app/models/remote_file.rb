# frozen_string_literal: true

require 'rclone_util'

# RemoteFile is a class representing a file on a remote file system.
class RemoteFile
  include FilePermissions

  attr_reader :path, :remote

  delegate :basename, :descend, :parent, :join, :to_s, to: :path

  # directory/size kwargs avoid extra rclone calls when building listing hashes from ls.
  def initialize(path, remote, directory: nil, size: nil)
    # accepts both String and Pathname
    # avoids converting to Pathname in every function
    @path = Pathname.new(path)
    @remote = remote
    @directory = directory
    @size = size
  end

  def remote_type
    @remote_type ||= RcloneUtil.remote_type(remote)
  end

  def raise_if_cant_access_directory_contents; end

  def directory?
    return @directory unless @directory.nil?

    RcloneUtil.directory?(remote, path)
  end

  def file?
    !directory?
  end

  def readable?
    true
  end

  def ls
    files = RcloneUtil.ls(remote, path)
    # Need to return same fields as PosixFile.
    # owner, mode and dev are not defined for remote files, leaving them empty
    files.map do |file|
      is_dir = file['IsDir']
      entry_size = is_dir ? nil : file['Size']
      entry = RemoteFile.new(file['Path'], remote, directory: is_dir, size: entry_size)
      {
        id:           file['Path'],
        name:         file['Name'],
        size:         entry_size,
        directory:    is_dir,
        date:         DateTime.parse(file['ModTime']).to_time.to_i,
        owner:        '',
        mode:         '',
        dev:          0,
        downloadable: entry.listing_downloadable?,
        editable:     entry.listing_editable?
      }
    end.select do |stats|
      valid_encoding = stats[:name].to_s.valid_encoding?
      Rails.logger.warn("Not showing file '#{stats[:name]}' because it is not a UTF-8 filename.") unless valid_encoding
      valid_encoding
    end.sort_by { |p| [p[:directory] ? 0 : 1, p[:name]] }
  end

  def can_download_as_zip?(timeout: Configuration.download_dir_timeout_seconds,
                           download_directory_size_limit: Configuration.download_dir_max)
    [false, 'Downloading remote files as zip is currently not supported']
  end

  def can_download_file?
    download_file_size_limit = Configuration.download_file_max
    can_download = size <= download_file_size_limit
    error = if can_download
              nil
            else
              I18n.t('dashboard.files_file_too_large',
                     download_file_size_limit: download_file_size_limit)
            end
    [can_download, error]
  end

  # Low-level writable check used by FilePermissions#editable!.
  def writable_file?
    !directory?
  rescue StandardError
    false
  end

  def read(&block)
    RcloneUtil.cat(remote, path, &block)
  end

  def touch
    RcloneUtil.touch(remote, path)
  end

  def mkdir
    RcloneUtil.mkdir(remote, path)
  end

  def write(content)
    RcloneUtil.write(remote, path, content)
  end

  def handle_upload(tempfile)
    # Start a transfer that moves the Rack tempfile to the remote.
    transfer = RemoteTransfer.build(
      action:      'mv',
      files:       { tempfile.path => path.to_s },
      src_remote:  RcloneUtil::LOCAL_FS_NAME,
      dest_remote: remote,
      tempfile:    tempfile
    )
    transfer.tap(&:perform_later)
  end

  def size
    return @size unless @size.nil?

    RcloneUtil.size(remote, path)['bytes']
  end

  def mime_type
    # Rclone does not return same mime types as `file -b --mime-type` used in PosixFile
    # Results in shell scripts not being viewable as they are application/x-sh and not text/x-shellscript
    #
    # TODO: Could something like `rclone cat --head <N> <remote>:<path> | file -b --mime-type -`
    # be used here to have consistent filetypes with PosixFile
    RcloneUtil.mime_type(remote, path)
  end

  # allow implicit conversion to String
  def to_str
    to_s
  end
end
