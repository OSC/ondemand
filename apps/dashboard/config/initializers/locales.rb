# frozen_string_literal: true

# Setup locales by adding to the locale path, setting the default and setting fallbacks

extra_locales = Pathname.new(::Configuration.locales_root).join('*.{yml,rb}')
base_locales = Rails.application.config.root.join('config', 'locales', '*.{yml,rb}')

Rails.application.config.i18n.load_path += Dir[base_locales, extra_locales]
Rails.application.config.i18n.default_locale = ::Configuration.locale
Rails.application.config.i18n.fallbacks = [:en]

# 4.x shim: allow underscore locale tags (e.g. ja_JP) to resolve hyphenated
# locale files (ja-JP). Remove underscore support in 5.0.
Rails.application.config.after_initialize do
  I18n.backend.load_translations if I18n.backend.respond_to?(:load_translations)

  I18n.available_locales.dup.each do |loc|
    next unless loc.to_s.include?('-')

    underscore = loc.to_s.tr('-', '_').to_sym
    next if I18n.available_locales.include?(underscore)

    I18n.backend.store_translations(underscore, { ood_locale_alias: loc.to_s })
    I18n.fallbacks.map(underscore => [loc, :en]) if I18n.respond_to?(:fallbacks)
  end

  # Prefer the hyphenated form when config still uses underscores
  configured = ::Configuration.locale.to_s
  if configured.include?('_')
    hyphenated = configured.tr('_', '-').to_sym
    I18n.default_locale = hyphenated if I18n.available_locales.include?(hyphenated)
  end
end
