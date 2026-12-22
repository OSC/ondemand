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

  # Convert a locale symbol or string into canonical BCP 47 subtag casing
  # (e.g. :ja_JP -> "ja-JP", "fr_ca" -> "fr-CA", "zh_hans_cn" -> "zh-Hans-CN").
  def to_bcp47(locale = I18n.locale)
    parts = locale.to_s.strip.tr('_', '-').split('-').reject(&:empty?)
    return 'en' if parts.empty?

    parts.each_with_index.map do |subtag, idx|
      if idx.zero?
        subtag.downcase
      elsif subtag.length == 4 && subtag.match?(/\A[a-zA-Z]{4}\z/)
        subtag.capitalize
      elsif (subtag.length == 2 && subtag.match?(/\A[a-zA-Z]{2}\z/)) || subtag.match?(/\A\d{3}\z/)
        subtag.upcase
      else
        subtag
      end
    end.join('-')
  end
end