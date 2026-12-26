# frozen_string_literal: true

class ApplicationController < ActionController::Base
  # Prevent CSRF attacks by raising an exception.
  # For APIs, you may want to use :null_session instead.
  protect_from_forgery with: :exception

  before_action :set_locale

  def set_locale
    # Underscore tags (e.g. ja_JP) are normalized to BCP 47 (ja-JP) as a 4.x shim; remove in 5.0.
    I18n.locale = ::Configuration.locale.to_s.tr('_', '-').to_sym
  rescue I18n::InvalidLocale => e
    logger.warn "I18n::InvalidLocale #{::Configuration.locale}: #{e.message}"
  end
end
