# frozen_string_literal: true

# Setup locales by adding to the locale path, setting the default and setting fallbacks
# Underscore tags (e.g. ja_JP) are normalized to BCP 47 (ja-JP) as a 4.x shim; remove in 5.0.

extra_locales = Pathname.new(::Configuration.locales_root).join('*.{yml,rb}')
base_locales = Rails.application.config.root.join('config', 'locales', '*.{yml,rb}')

Rails.application.config.i18n.load_path += Dir[base_locales, extra_locales]
Rails.application.config.i18n.default_locale = ::Configuration.locale.to_s.tr('_', '-').to_sym
Rails.application.config.i18n.fallbacks = [:en]
