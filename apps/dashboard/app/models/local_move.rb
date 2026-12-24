# frozen_string_literal: true

require 'fiddle'
require 'fileutils'
require 'pathname'
require 'tmpdir'

# Publish at exactly the requested name, even if another job creates a
# directory there. FileUtils.mv can replace a file or move into a directory.
module LocalMove
  AT_FDCWD = -100
  RENAME_NOREPLACE = 1

  def self.call(source, destination)
    rename_exclusive(source, destination)
  rescue Errno::EXDEV
    move_across_devices(source, destination)
  end

  def self.move_across_devices(source, destination)
    parent = File.dirname(destination)
    if File.lstat(source).directory?
      Pathname.new(parent).realpath.ascend do |ancestor|
        raise ArgumentError, 'cannot move a directory into itself' if File.identical?(source, ancestor)
      end
    end

    # Claim the source before copying. Never unlink its public name, which
    # another process may reuse during a long transfer. A block here would
    # recursively delete the original if the rollback itself failed.
    holding = Dir.mktmpdir('.ood-move-source-', File.dirname(source))
    claimed = File.join(holding, 'entry')
    rename_exclusive(source, claimed)
    begin
      publish_copy(claimed, destination)
    rescue StandardError => failure
      begin
        rename_exclusive(claimed, source)
      rescue SystemCallError => rollback
        raise IOError, "#{failure.message}. Cannot restore #{source} (#{rollback.message}). " \
                       "Recover the original from #{claimed}"
      end
      raise
    end
    FileUtils.remove_entry_secure(claimed)
  ensure
    # Never recursively clean a directory that may hold a recovery copy.
    Dir.rmdir(holding) if holding && Dir.empty?(holding)
  end
  private_class_method :move_across_devices

  def self.publish_copy(claimed, destination)
    Dir.mktmpdir('.ood-move-', File.dirname(destination)) do |dir|
      staged = File.join(dir, 'entry')
      FileUtils.copy_entry(claimed, staged, true, false)
      rename_exclusive(staged, destination)
    end
  end
  private_class_method :publish_copy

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
