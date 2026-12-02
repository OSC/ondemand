# frozen_string_literal: true

module FilePermissions
  # Listing helpers for UI flags. Zip size limits stay in can_download_as_zip?.
  def listing_downloadable?
    return false unless Configuration.download_enabled?
    return false unless directory? || file?
    return false unless readable?

    return true if directory?

    size.to_i <= Configuration.download_file_max
  end

  def listing_editable?
    return false unless Configuration.download_enabled?
    return false if directory?

    size.to_i <= editor_max_size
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

  # Requires downloads enabled so edit links stay aligned with download UX.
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

  # Returns false for non-directories.
  def directory_accessible?
    return false unless directory?
    return false if local? && !allowlisted?

    readable? && executable_path?
  end

  # Authoritative download check. UI listing should use listing_downloadable?.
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

  # Consults Configuration and allowlist for whether file content is restricted
  # (unlike directory_accessible?, which only covers browsing a directory listing).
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
