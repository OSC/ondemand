# frozen_string_literal: true

require 'fiddle'
require 'fileutils'
require 'tmpdir'

# Publish at exactly the requested name, even if another job creates a
# directory there. FileUtils.mv can replace a file or move into a directory.
module LocalMove
  AT_FDCWD = -100
  RENAME_NOREPLACE = 1

  def self.call(source, destination)
    rename_exclusive(source, destination)
  rescue Errno::EXDEV
    # A cross-device rename cannot be atomic. Copy privately on the target
    # filesystem and keep the source until publication has succeeded.
    parent = File.dirname(destination)
    if File.lstat(source).directory?
      Pathname.new(parent).realpath.ascend do |ancestor|
        raise ArgumentError, 'cannot move a directory into itself' if File.identical?(source, ancestor)
      end
    end

    Dir.mktmpdir('.ood-move-', parent) do |dir|
      staged = File.join(dir, 'entry')
      FileUtils.copy_entry(source, staged, true, false)
      rename_exclusive(staged, destination)
    end
    FileUtils.remove_entry_secure(source)
  end

  # Fail closed on systems without Linux renameat2 or filesystem support.
  # A separate existence check followed by File.rename is racy.
  def self.rename_exclusive(source, destination)
    int = Fiddle::TYPE_INT
    ptr = Fiddle::TYPE_VOIDP
    rename = Fiddle::Function.new(Fiddle::Handle::DEFAULT['renameat2'], [int, ptr, int, ptr, int], int)
    result = rename.call(AT_FDCWD, source, AT_FDCWD, destination, RENAME_NOREPLACE)
    raise SystemCallError.new("moving #{source} to #{destination}", Fiddle.last_error) unless result.zero?
  rescue Fiddle::DLError
    raise Errno::ENOSYS, 'exclusive rename is unavailable'
  end
  private_class_method :rename_exclusive
end
