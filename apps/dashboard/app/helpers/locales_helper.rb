module LocalesHelper

  # The locales available for the user to select, as [name, code] pairs.
  # Uses supported_locales (admin-configured via OOD_SUPPORTED_LOCALES, not
  # I18n.available_locales) to exclude locales contributed by gems (e.g.
  # dotiw) that lack dashboard translations. fallback: false prevents
  # untranslated locale_name keys from falling back to :en and showing
  # "English" for every locale.
  def locale_options
    UserCustomization.supported_locales.map do |loc|
      [I18n.t('dashboard.locale_name', locale: loc, fallback: false, default: loc.to_s), loc.to_s]
    end
  end

  # Convert a locale symbol or string into a capitalized display label
  def locale_label(locale = I18n.locale)
    locale.to_s.strip.tr('_', '-').upcase
  end
end