# frozen_string_literal: true

class UserCustomization
  include Singleton
  include UserSettingStore
    
  attr_reader :custom_files_favorites, :custom_locale

  class << self
    # A list of methods that the controller will allow to be called from update_customization_path
    # Every supported action modifies customization in a clear way, and raises if it fails
    def supported_actions
      [:add_files_favorite, :delete_files_favorite, :rename_files_favorite, :set_locale].freeze
    end
    
    def favorite_paths
      favorite_paths_with_origin.map {|f| f[:favorite]}
    end

    def favorite_paths_with_origin
      OodFilesApp.new.favorite_paths.map do |system_favorite| 
        {favorite: system_favorite, origin: :system}
      end + favorites_from_array(instance.custom_files_favorites)
    end

    def locale
      instance.custom_locale.nil? ? Configuration.locale.to_s : instance.custom_locale
    end

    def supported_locales
      @supported_locales ||= Configuration.locales_root.glob('*.{yml,rb}').tap do |custom_files|
        # Detect customizations, and use default locales if there are no customized ones
        custom_files.concat(Rails.application.config.root.join('config', 'locales').glob('*.{yml,rb}')) if custom_files.empty?
      end.map { |path| path.basename('.*').to_s }.filter { |key| I18n.locale_available?(key) }
    end

    private

    def favorites_from_array(favorites)
      favorites.map do |favorite|
        title = favorite[:title].to_s.length > 0 ? favorite[:title] : nil
        {favorite: FavoritePath.new(favorite[:path], title: title), origin: :custom}
      end
    end
  end

  def initialize
    @custom_files_favorites ||= user_settings[:files_favorites].to_a

    locale_setting = user_settings[:locale].to_s
    if validate_locale?(locale_setting)
      @custom_locale = locale_setting
    else
      # clear out an invalid selection, but don't write nil if empty
      update_locale(nil) unless user_settings[:locale].nil?
    end
  end

  def add_files_favorite(favorite_path)
    validate_favorite_path!(favorite_path)
    @custom_files_favorites << { title: '', path: favorite_path }
    update_favorites
  end

  def delete_files_favorite(path)
    removed = @custom_files_favorites.delete(find_favorite(path))
    raise "Failed to delete favorite with path #{path.inspect}" if removed.nil?
    
    update_favorites
  end

  def rename_files_favorite(json)
    args = JSON.parse(json)
    favorite = find_favorite(args['path'])
    raise "Could not find favorite with path #{args['path'].inspect}" if favorite.nil?
  
    favorite[:title] = args['name']
    update_favorites
  end

  def set_locale(locale)
    validate_locale!(locale)
    I18n.locale = locale
    update_locale(locale)
  end

  private

  def update_favorites
    update_user_settings({ files_favorites: custom_files_favorites })
  end

  def find_favorite(path)
    custom_files_favorites.find {|f| f[:path] == path}
  end

  def validate_favorite_path!(path)
    raise "Favorite already exists for path #{path.inspect}" unless find_favorite(path).nil?

    msg = "Invalid path specified: #{path.inspect}"
    raise msg unless File.absolute_path?(path) && File.directory?(path) && File.readable?(path) && AllowlistPolicy.default.permitted?(path)
  end

  def update_locale(locale)
    @custom_locale = locale
    update_user_settings({ locale: locale })
  end
  
  def validate_locale!(locale)
    reason = nil
    if !self.class.supported_locales.include?(locale) 
      reason = "Locale #{locale.inspect} is not approved. Please contact an administrator to enable this locale"
    elsif !I18n.locale_available?(locale)
      reason = "Could not find a matching locale file for #{locale.inspect}. Please check your 'OOD_LOCALES_ROOT' configuration."
    end

    raise reason if reason
  end

  def validate_locale?(locale)
    validate_locale!(locale)
    true
  rescue StandardError
    false
  end
end
