# PosixTransfer is a class for transferring local files.
class PosixTransfer < Transfer

  validates_each :files do |record, _attr, files|

    if record.move? || record.copy?
      conflicts = files.values.select { |f| File.exist?(f) || File.symlink?(f) }
      record.errors.add :files, "these files already exist: #{conflicts.join(', ')}" if conflicts.present?

      non_existant = files.keys.reject { |f| File.exist?(f) }
      record.errors.add :files, "cannot copy or move files that do not exist: #{non_existant.join(', ')}" if non_existant.present?
    end

    files.each do |k, v|
      record.errors.add :files, "#{k} is not included under ALLOWLIST_PATH" unless AllowlistPolicy.default.permitted?(k.to_s)
      # rm commands are [{ k => nil}] - nil values
      record.errors.add :files, "#{v} is not included under ALLOWLIST_PATH" if !v.nil? && !AllowlistPolicy.default.permitted?(v.to_s)
    end
  end

  class << self
    def transfers
      # all transfers stored in the Transfer class
      Transfer.transfers
    end

    def build(action:, files:)
      if files.is_a?(Array)
        # rm action will want to provide an array of files
        # so if it is an Array we convert it to a hash:
        #
        # convert [a1, a2, a3] to {a1 => nil, a2 => nil, a3 => nil}
        files = Hash[files.map { |f| [f, nil] }].with_indifferent_access
      end

      self.new(action: action, files: files)
    end
  end

  # number of files to copy, move or delete
  def steps
    return @steps if @steps

    names = files.keys.map { |f| File.basename(f) }

    # a move to a different device does a cp then mv
    if action == 'mv' && mv_to_same_device?
      @steps = files.count
    elsif copy?
      @steps = files.keys.sum do |source|
        path = copy_source(source)
        count_copy_entries(path, root: true)
      end
    elsif remove?
      @steps = names.size
    else
      @steps = PosixFile.num_files(from, names)
      @steps *= 2 if action == 'mv'
    end

    @steps
  end

  # PosixTransfer no longer issues CLI commands to transfer files.
  def commands
    []
  end

  def perform
    self.status = OodCore::Job::Status.new(state: :running)
    self.started_at = Time.now.to_i

    # calculate number of steps prior to starting the removal of files
    steps

    action_sym = action.to_sym
    if respond_to?(action_sym)
      send(action_sym)
      complete!
    else
      errors.add(:base, "Unknown action: #{action.inspect}")
    end

  rescue => e
    errors.add :base, e.message
  ensure
    self.status = OodCore::Job::Status.new(state: :completed)
  end

  def from
    File.dirname(files.keys.first) if files.keys.first
  end

  def to
    File.dirname(files.values.first) if files.values.first
  end

  def target_dir
    # directory where files are being moved/copied to OR removed from
    if action == "rm"
      Pathname.new(from).cleanpath if from
    else
      Pathname.new(to).cleanpath if to
    end
  end

  def synchronous?
    mv_to_same_device?
  end

  def mv_to_same_device?
    action == "mv" && from && to && PosixFile.stat(from)[:dev] == PosixFile.stat(File.dirname(to))[:dev]
  end

  def rm
    files.keys.each_with_index do |file, idx|
      FileUtils.remove_entry_secure(file)
      update_percent(idx + 1)
    rescue => e
      errors.add(:remove, e.message)
    end
  end

  def cp
    @current_cp_step = 0

    files.each do |cp_info|
      src = copy_source(cp_info[0])
      dest = Pathname.new(cp_info[1])

      reserve_copy_directory(src, dest)
      cp_r(src, dest)
    rescue => e
      Rails.logger.warn("error encountered during copy: #{e}")
      errors.add(:copy, e.message)
    end
  end

  def cp_r(src, dest, root = dest)
    # Predicate methods silently return false when the entry has disappeared.
    stat = src.lstat
    if stat.symlink? || stat.file?
      cp_single(src, dest)
    elsif stat.directory?
      empty = src.empty?
      if empty || !dest.directory?
        FileUtils.mkdir_p(dest)
        inc_cp_percent
      end
      unless empty
        Dir.each_child(src) do |name|
          child = src.join(name)
          # Never walk back into the newly reserved output directory.
          raise ArgumentError, "cannot copy a directory into itself" if child.lstat.directory? && File.identical?(child, root)

          cp_r(child, dest.join(name), root)
        end
      end
    end
  end

  def cp_single(src, dest)
    dest_parent = dest.parent.to_s
    # TODO: probably need to preserve permissions here.
    unless File.exist?(dest_parent)
      FileUtils.mkdir_p(dest_parent)
      inc_cp_percent
    end

    if src.symlink?
      File.symlink(src.readlink, dest)
    else
      copy_regular_file(src, dest)
    end

    inc_cp_percent
  end

  # FIXME: copy commands are the only thing that use their own variable
  # for how many steps it's taken. We should find a way to refactor this.
  def inc_cp_percent
    @current_cp_step += 1
    update_percent([@current_cp_step, steps].min)
  end

  def mv
    files.each_with_index do |cp_info, idx|
      src = cp_info[0]
      dest = cp_info[1]
      FileUtils.move(src, dest, secure: true)
      update_percent(idx + 1)
    end
  rescue => e
    errors.add(:move, e.message)
  end

  private

  # The root is reserved before cp_r and only advances progress when empty.
  def count_copy_entries(path, root: false)
    stat = path.lstat
    return 1 if stat.symlink? || stat.file?
    return 0 unless stat.directory?

    count = root ? 0 : 1
    Dir.each_child(path) do |name|
      count += count_copy_entries(path.join(name))
    end
    [count, 1].max
  rescue SystemCallError
    # The worker reports the failure for this item and continues the batch.
    1
  end

  def reserve_copy_directory(src, dest)
    return if src.symlink? || !src.directory?

    FileUtils.mkdir_p(dest.dirname)
    Dir.mkdir(dest)
  end

  def copy_regular_file(src, dest)
    real_src = src.realpath
    AllowlistPolicy.default.validate!(real_src.to_s)
    File.open(real_src, 'rb') do |input|
      flags = File::WRONLY | File::CREAT | File::EXCL
      File.open(dest, flags, input.stat.mode) do |output|
        IO.copy_stream(input, output)
      end
    end
  end

  # A trailing slash makes lstat follow a directory link. Preserve '..'
  # across symlinked ancestors and leave the filesystem root intact.
  def copy_source(path)
    Pathname.new(path.to_s.sub(%r{([^/])/+\z}, '\1'))
  end
end
