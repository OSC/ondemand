# frozen_string_literal: true

# Setup locales by adding to the locale path, setting the default and setting fallbacks

extra_locales = Pathname.new(::Configuration.locales_root).join('*.{yml,rb}')
base_locales = Rails.application.config.root.join('config', 'locales', '*.{yml,rb}')

Rails.application.config.i18n.load_path += Dir[base_locales, extra_locales]
Rails.application.config.i18n.default_locale = ::Configuration.locale
Rails.application.config.i18n.fallbacks = [:en]

# 4.x shim: map underscore locale config (e.g. ja_JP) to hyphenated locale data
# (ja-JP). Remove underscore support in 5.0.
Rails.application.config.after_initialize do
  configured = ::Configuration.locale.to_s
  if configured.include?('_')
    hyphenated = configured.tr('_', '-').to_sym
    I18n.default_locale = hyphenated if I18n.available_locales.include?(hyphenated)
  end
end
