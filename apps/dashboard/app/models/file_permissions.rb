# frozen_string_literal: true

module FilePermissions
  # Directories also need to be executable.
  def accessible?
    return false if local? && !allowlisted?
    return false unless readable?

    !directory? || executable_path?
  end

  def openable!
    content_permitted!
    raise StandardError, I18n.t('dashboard.files_directory_download_unauthorized') unless file?

    can_download, error = can_download_file?
    raise StandardError, error unless can_download

    true
  end

  def openable?
    openable!
  rescue StandardError
    false
  end

  # Editable files are always downloadable too.
  def editable!
    content_permitted!
    raise StandardError, "#{self} is not an editable file" unless writable_file?

    max = editor_max_size
    if size > max
      human_max = ActiveSupport::NumberHelper.number_to_human_size(max)
      raise StandardError, "#{self} exceeds editor limit of #{human_max}. Please download the file to edit or view it locally."
    end

    true
  end

  def editable?
    editable!
  rescue StandardError
    false
  end

  # Directory sizes are expensive, so they're checked in the controller.
  def downloadable!
    return openable! if file?

    content_permitted!
    raise StandardError, I18n.t('dashboard.files_directory_download_unauthorized') unless directory? && readable?

    true
  end

  def downloadable?
    downloadable!
  rescue StandardError
    false
  end

  private

  # Checks Configuration and the allowlist.
  def content_permitted!
    raise StandardError, I18n.t('dashboard.files_download_not_enabled') unless Configuration.download_enabled?
    if local? && !allowlisted?
      raise StandardError, "#{self} does not have an ancestor directory specified in ALLOWLIST_PATH"
    end

    self
  end

  def editor_max_size
    [Configuration.file_editor_max_size, Configuration.download_file_max].min
  end

  def local?
    is_a?(PosixFile)
  end

  def allowlisted?
    AllowlistPolicy.default.permitted?(path.to_s)
  end

  # RemoteFile has no POSIX mode bits from rclone; treat remotes as executable
  # for browse checks (favorites already skip access checks for remote? paths).
  def executable_path?
    !local? || path.executable?
  end
end
