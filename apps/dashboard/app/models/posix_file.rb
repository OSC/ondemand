# PosixFile is a class representing a file on a local file system.
class PosixFile

  attr_reader :path, :stat

  delegate :basename, :descend, :parent, :join, :to_s, :read, :write, :mkdir, to: :path
  delegate :directory?, :realpath, :readable?, :file?, :exist?, to: :path
  delegate :size, to: :stat

  # include to give us number_to_human_size
  include ActionView::Helpers::NumberHelper

  class << self
    def stat(path)
      PosixFile.new(path).to_h
    end

    def num_files(from, names)
      names.map do |name|
        path = Pathname.new(Pathname.new(from).join(name))
        if path.file? || path.symlink?
          1
        elsif path.directory?
          Dir.glob("#{path}/**/*", File::FNM_DOTMATCH).length
        else
          # not real?
          0
        end
      end.sum
    end

    def username(uid)
      begin
        Etc.getpwuid(uid).name
      rescue
        uid.to_s
      end
    end

    def username_from_cache(uid)
      @username_for_ids ||= Hash.new do |h, key|
        h[key] = username(key)
      end

      @username_for_ids[uid]
    end
  end

  def initialize(path)
    # accepts both String and Pathname
    # avoids converting to Pathname in every function
    @path = Pathname.new(path)
    begin
      @stat = @path.lstat
    rescue Errno::ENOENT, Errno::EACCES
      @stat = nil
    end
  end

  def to_h
    return { name: basename } if stat.nil?

    {
      id:           "dev-#{stat.dev}-inode-#{stat.ino}",
      name:         basename,
      size:         directory? ? nil : stat.size,
      directory:    directory?,
      date:         stat.mtime.to_i,
      owner:        PosixFile.username_from_cache(stat.uid),
      mode:         stat.mode,
      dev:          stat.dev,
      downloadable: downloadable?
    }
  end

  def downloadable?
    Configuration.download_enabled? && (directory? || file?) && readable?
  end

  def human_size
    directory? ? '-' : number_to_human_size(stat.size, precision: 3)
  end

  def raise_if_cant_access_directory_contents
    # try to actually access directory contents
    # if an exception is raised, we do not have access
    path.each_child.first
  end

  #FIXME: a more generic name for this?
  FileToZip = Struct.new(:path, :relative_path, :realpath)

  PATHS_TO_FILTER = ['.', '..'].freeze

  def files_to_zip
    expanded = path.expand_path

    expanded.glob('**/*', File::FNM_DOTMATCH).reject do |p|
      PATHS_TO_FILTER.include?(p.basename.to_s)
    end.select do |path|
      AllowlistPolicy.default.permitted?(path.realpath.to_s)
    rescue StandardError
      false
    end.map do |path|
      FileToZip.new(path.to_s, path.relative_path_from(expanded).to_s, path.realpath.to_s)
    end
  end

  def ls
    path.each_child.filter_map do |child_path|
      PosixFile.new(child_path).listing_entry
    end.sort_by { |p| [ p[:directory] ? 0 : 1, p[:name] ] }
  end

  def valid?
    valid_realpath? && valid_encoding?
  end

  def valid_realpath?
    return false if stat.nil? || !path.exist?

    if stat.symlink?
      AllowlistPolicy.default.permitted?(realpath) && AllowlistPolicy.default.permitted?(path)
    else
      AllowlistPolicy.default.permitted?(path)
    end
  end

  def valid_encoding?
    valid = basename.to_s.valid_encoding?
    Rails.logger.warn("Not showing file '#{basename}' because it is not a UTF-8 filename.") unless valid
    valid
  end

  def editable?
    path.file? && path.readable? && path.writable?
  end

  def touch
    FileUtils.touch(path)
  end

  def mv_from(src)
    FileUtils.mv(src, path)
  end

  def handle_upload(tempfile)
    path.parent.mkpath unless path.parent.directory?

    mode = if path.exist?
             # file already exists, so use it's existing permissions
             path.stat.mode
           else
             # Apply the user's umask on top of 0666 (-rw-rw-rw-), since the file doesn't need to be executable.
             0o666 & (0o777 ^ File.umask)
           end

    FileUtils.mv tempfile, path.to_s
    File.chmod(mode, path.to_s)

    begin
      gid = path.parent.stat.gid
      path.chown(nil, gid) if path.parent.setgid?
    rescue StandardError => e
      Rails.logger.info("Cannot change group ownership of #{path} to #{gid} because of error: #{e}")
    end

    nil
  end

  def can_download_as_zip?(timeout: Configuration.download_dir_timeout_seconds, download_directory_size_limit: Configuration.download_dir_max)
    can_download = false
    error = nil

    if ! (directory? && path.readable? && path.executable?)
      error = I18n.t('dashboard.files_directory_download_unauthorized')
    else
      # Determine the size of the directory.
      o, e, s = Open3.capture3("timeout", "#{timeout}s", "du", "-cbLs", path.to_s)

      # Catch SIGTERM.
      if s.exitstatus == 124
        error = I18n.t('dashboard.files_directory_size_calculation_timeout')
      elsif !(s.success? || s.exitstatus == 1) # du exits with status 1 if it encounters a broken symlink
        error = I18n.t('dashboard.files_directory_size_unknown', exit_code: s.exitstatus, error: e)
      else
        # Example output from: du -cbLs $path
        #
        #    496184  $path
        #    496184  total
        #
        size = o&.split&.first

        if size.blank?
          error = I18n.t('dashboard.files_directory_size_calculation_error')
        elsif s.exitstatus == 1 && size.to_i.to_s != size # du may have been successful, check if size really is an integer
          error = I18n.t('dashboard.files_directory_size_unknown', exit_code: s.exitstatus, error: e)
        elsif size.to_i > download_directory_size_limit
          error = I18n.t('dashboard.files_directory_too_large', download_directory_size_limit: download_directory_size_limit)
        else
          can_download = true
        end
      end
    end

    return can_download, error
  end

  # This serves the same function as can_download_as_zip?, but for files
  def can_download_file?
    download_file_size_limit = Configuration.download_file_max
    unless file? && readable?
      error = I18n.t('dashboard.files_directory_download_unauthorized')
      return [false, error]
    end
    can_download = stat.size <= download_file_size_limit
    error = can_download ? nil : I18n.t('dashboard.files_file_too_large', download_file_size_limit: download_file_size_limit)
    [can_download, error]
  end

  def mime_type
    type = %x[ file -b --mime-type #{path.to_s.shellescape} ].strip

    # unfortunately, with the file command, we have this:
    #
    # > If the file named by the file operand does not exist, cannot be read,
    # > or the type of the file named by the file operand cannot be determined,
    # > this is not be considered an error that affects the exit status.
    #
    # so instead we validate it against a regex that match mimetypes
    raise "not valid mimetype: #{type}" unless type =~ /\A\w+\/[-+\.\w]+\z/

    # if you touch a file and it is empty, the mime type is "inode/x-empty"
    # but in our interaction with the file we would treat this as "text/plain"
    # so we return "text/plain" so web browsers treat it as so
    if type == "inode/x-empty"
      "text/plain"
    else
      type
    end
  end

  # allow implicit conversion to String
  def to_str
    to_s
  end

  def allowed_dangling_symlink?
    dangling_symlink? && valid_encoding? && dangling_symlink_allowed?
  end

  protected

  def listing_entry
    return to_h if valid?
    return unless allowed_dangling_symlink?

    to_h.merge(dangling_symlink: true, directory: false, downloadable: false)
  rescue Errno::ENOENT, Errno::ENOTDIR
    # An entry or its target can disappear after the existence check.
    nil
  end

  private

  def dangling_symlink_allowed?
    policy = AllowlistPolicy.default
    parent = path.dirname.realpath
    target = path.readlink
    return false unless target.to_s.valid_encoding?

    policy.permitted?(parent) && policy.permitted?(parent.join(target))
  rescue SystemCallError
    false
  end

  def dangling_symlink?
    return false unless stat&.symlink?

    path.stat
    false
  rescue Errno::ENOENT, Errno::ENOTDIR
    true
  rescue SystemCallError
    # Only missing or non-directory targets are safe to classify as dangling.
    false
  end
end
