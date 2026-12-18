# PosixTransfer is a class for transferring local files.
class PosixTransfer < Transfer

  validates_each :files do |record, _attr, files|

    if record.move? || record.copy?
      conflicts = files.values.select { |f| File.exist?(f) || File.symlink?(f) }
      record.errors.add :files, "these files already exist: #{conflicts.join(', ')}" if conflicts.present?

      missing = files.keys.reject do |source|
        File.exist?(source) || (record.copy? && File.symlink?(source) && PosixFile.new(source).allowed_dangling_symlink?)
      end
      record.errors.add :files, "cannot copy or move files that do not exist: #{missing.join(', ')}" if missing.present?
    end

    files.each do |k, v|
      record.errors.add :files, "#{k} is not included under ALLOWLIST_PATH" unless AllowlistPolicy.default.permitted?(k.to_s)
      # rm commands are [{ k => nil}] - nil values
      record.errors.add :files, "#{v} is not included under ALLOWLIST_PATH" if !v.nil? && !AllowlistPolicy.default.permitted?(v.to_s)
    end
  end

  validate :validate_single_copy_destination, if: :copy?

  def initialize(attributes = {})
    super
    @state_lock = Mutex.new
    @cancellation_requested = false
    @canceled = false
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

    @steps = if copy?
      files.keys.sum { |source| count_copy_entries(copy_source(source)) }
    else
      # Each move or removal advances once per top-level entry.
      files.size
    end

    @steps
  end

  # PosixTransfer no longer issues CLI commands to transfer files.
  def commands
    []
  end

  def perform
    return unless start_transfer

    begin
      steps
      return if stop_for_cancellation?

      case action
      when COPY_ACTION then cp
      when MOVE_ACTION then mv
      when REMOVE_ACTION then rm
      else errors.add(:base, "Unknown action: #{action.inspect}")
      end
    rescue StandardError => e
      errors.add(:base, e.message)
    ensure
      @state_lock.synchronize { finish_transfer }
    end
  end

  def cancelable?
    @state_lock.synchronize { active_transfer? && !@cancellation_requested }
  end

  def cancellation_requested?
    @state_lock.synchronize { @cancellation_requested }
  end

  def canceled?
    @state_lock.synchronize { @canceled }
  end

  def cancel
    @state_lock.synchronize do
      return @canceled if status&.completed?
      return true if @cancellation_requested
      return false unless active_transfer?

      @cancellation_requested = true
      if status.queued?
        @canceled = true
        finish_transfer
      end
      true
    end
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

  def affected_dirs
    paths = if move?
      files.keys + files.values
    elsif copy?
      files.values
    else
      files.keys
    end
    paths.compact.map { |path| Pathname.new(path).dirname.cleanpath.to_s }.uniq
  end

  def synchronous?
    mv_to_same_device?
  end

  def mv_to_same_device?
    move? && files.any? && files.all? do |source, destination|
      File.lstat(source).dev == File.stat(File.dirname(destination)).dev
    rescue SystemCallError
      false
    end
  end

  def rm
    files.keys.each_with_index do |file, idx|
      break if stop_for_cancellation?

      FileUtils.remove_entry_secure(file)
      update_percent(idx + 1)
    rescue => e
      errors.add(:remove, e.message)
    end
  end

  def cp
    @current_cp_step = 0

    files.each do |cp_info|
      break if stop_for_cancellation?

      src = copy_source(cp_info[0])
      dest = Pathname.new(cp_info[1])

      validate_copy_destination(src, dest)
      break if stop_for_cancellation?

      cp_r(src, dest)
    rescue => e
      Rails.logger.warn("error encountered during copy: #{e}")
      errors.add(:copy, e.message)
    end
  end

  def cp_r(src, dest)
    # Predicate methods silently return false when the entry has disappeared.
    stat = src.lstat
    if stat.symlink? || stat.file?
      cp_single(src, dest)
    elsif stat.directory?
      empty = src.empty?
      FileUtils.mkdir_p(dest.dirname) unless dest.dirname.directory?
      if empty
        Dir.mkdir(dest, stat.mode & 0o1777)
      else
        # Failed or canceled copies must leave incomplete directories private.
        Dir.mkdir(dest, 0o700)
        final_mode = copied_directory_mode(stat, dest)
        Dir.each_child(src) do |name|
          return if stop_for_cancellation?

          cp_r(src.join(name), dest.join(name))
          return if canceled?
        end
        # Avoid clearing inherited setgid when no mode change is needed.
        dest.chmod(final_mode) unless (dest.stat.mode & 0o3777) == final_mode
      end
      inc_cp_percent
    end
  end

  def cp_single(src, dest)
    FileUtils.mkdir_p(dest.dirname) unless dest.dirname.directory?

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
      break if stop_for_cancellation?

      src = cp_info[0]
      dest = cp_info[1]
      FileUtils.move(src, dest, secure: true)
      update_percent(idx + 1)
    end
  rescue => e
    errors.add(:move, e.message)
  end

  private

  def start_transfer
    @state_lock.synchronize do
      return false if status&.running? || status&.completed?

      self.started_at = Time.now.to_i
      self.status = OodCore::Job::Status.new(state: :running)
      true
    end
  end

  def active_transfer?
    status&.queued? || status&.running?
  end

  # An in-flight operation may finish after the request. Only mark a
  # running job canceled when the worker actually leaves work undone.
  def stop_for_cancellation?
    @state_lock.synchronize { @canceled = @cancellation_requested }
  end

  def finish_transfer
    errors.add(:base, 'Transfer canceled') if @canceled
    complete!
    self.status = OodCore::Job::Status.new(state: :completed)
  end

  # Count source entries using the same link and file type rules as cp_r.
  # Walk one directory at a time so a large tree can be canceled while planning.
  def count_copy_entries(path)
    return 0 if cancellation_requested?

    stat = path.lstat
    return 1 if stat.symlink? || stat.file?
    return 0 unless stat.directory?

    count = 1
    Dir.each_child(path) do |name|
      break if cancellation_requested?

      count += count_copy_entries(path.join(name))
    end
    count
  rescue SystemCallError
    # Let the copy report the error for this item and continue the batch.
    1
  end

  def copied_directory_mode(source_stat, dest)
    mode = dest.stat.mode
    dest.chmod(0o700 | (mode & 0o2000)) if (mode & 0o700) != 0o700

    # The new destination inherited the parent's default ACL and setgid bit.
    # Let mkdir apply them (or the umask) inside this still-private directory.
    probe = dest.join('.ondemand-copy-mode')
    Dir.mkdir(probe, source_stat.mode & 0o1777)
    begin
      probe.stat.mode & 0o3777
    ensure
      Dir.rmdir(probe)
    end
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

  def validate_single_copy_destination
    # A batch can still copy its valid entries. The job checks those individually.
    return if files.size != 1 || errors.any?

    src, dest = files.first
    validate_copy_destination(copy_source(src), Pathname.new(dest), scan_descendants: false)
  rescue ArgumentError, SystemCallError => e
    errors.add(:files, e.message)
  end

  # Reject a destination that resolves to the source or one of its descendants.
  def validate_copy_destination(src, dest, scan_descendants: true)
    # A symlink to a directory is copied as a single link.
    return if src.symlink? || !src.directory?

    ancestors = resolve_copy_destination(dest).ascend.filter_map do |path|
      directory_identity(path.stat)
    rescue Errno::ENOENT
      nil
    end.to_set
    overlaps = ancestors.include?(directory_identity(src.stat))
    overlaps ||= scan_descendants && copy_contains_directory?(src, ancestors)
    return unless overlaps

    raise ArgumentError, "cannot copy a directory into itself: #{src} to #{dest}"
  end

  def copy_contains_directory?(src, identities)
    # Inspect one entry at a time. A bind mount can expose a descendant
    # through a separate path, but symlinks are copied without traversal.
    Dir.each_child(src) do |name|
      return false if stop_for_cancellation?

      child = src.join(name)
      stat = child.lstat
      next unless stat.directory?
      return true if identities.include?(directory_identity(stat))
      return true if copy_contains_directory?(child, identities)
      return false if canceled?
    end
    false
  end

  def directory_identity(stat)
    [stat.dev, stat.ino]
  end

  # Resolve existing ancestors even when the destination's parents do not exist.
  def resolve_copy_destination(path)
    path.realdirpath
  rescue Errno::ENOENT
    parent = path.dirname
    raise if parent == path

    resolve_copy_destination(parent).join(path.basename)
  end
end
