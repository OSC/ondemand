require 'test_helper'

class ConfigurationSingletonTest < ActiveSupport::TestCase
  def config_fixtures
    {
      OOD_CONFIG_D_DIRECTORY: "#{Rails.root}/test/fixtures/config/ondemand.d"
    }
  end

  def no_config_env
    {
      OOD_CONFIG_D_DIRECTORY: '/dev/null'
    }
  end

  test "should have default config root" do
    assert_equal Pathname.new("/etc/ood/config/apps/dashboard"), ConfigurationSingleton.new.config_root
  end

  test "can configure config root" do
    with_modified_env(OOD_APP_CONFIG_ROOT: '/path/to/config') do
      assert_equal Pathname.new('/path/to/config'), ConfigurationSingleton.new.config_root
    end
  end

  test "considers all .env files before reading config" do
    Dir.mktmpdir do |dir|
      with_modified_env(OOD_LOAD_EXTERNAL_CONFIG: 'true', OOD_CONFIG_D_DIRECTORY: nil) do
        dir = Pathname.new(dir)
        app_root = dir.join('app')
        config_d_dir = dir.join('ondemand.d')
        [app_root, config_d_dir].each(&:mkpath)
        app_root.join('.env').write("OOD_CONFIG_D_DIRECTORY=#{config_d_dir}")
        config_d_dir.join('test.yml').write("download_dir_timeout_seconds: 10")

        ConfigurationSingleton.any_instance.stubs(:app_root).returns(app_root)

        assert_equal 10, ConfigurationSingleton.new.download_dir_timeout_seconds
      end
    end
  end

  test "should not load external configuration by default if not production" do
    refute ConfigurationSingleton.new.load_external_config?
  end

  test "can enable external configuration if not production" do
    with_modified_env(OOD_LOAD_EXTERNAL_CONFIG: 'true') do
      assert ConfigurationSingleton.new.load_external_config?
    end
  end

  test "should load external configuration by default if production" do
    with_modified_env(RAILS_ENV: 'production') do
      assert ConfigurationSingleton.new.load_external_config?
    end
  end

  test "can disable external configuration if production" do
    with_modified_env(RAILS_ENV: 'production', OOD_LOAD_EXTERNAL_CONFIG: 'false') do
      refute ConfigurationSingleton.new.load_external_config?
    end
  end

  test "should load environment variables" do
    Dir.mktmpdir do |dir|
      env = Pathname.new(dir).join("env")
      File.open env, "w" do |f|
        f.write <<-EOT
          TEST_UNQUOTE=test_123
          TEST_QUOTE="another test"
          TEST_NUMBER=123
        EOT
      end

      with_modified_env(OOD_APP_CONFIG_ROOT: env.dirname.to_s, OOD_LOAD_EXTERNAL_CONFIG: 'true') do
        ConfigurationSingleton.new.load_dotenv_files
        assert_equal 'test_123', ENV['TEST_UNQUOTE']
        assert_equal 'another test', ENV['TEST_QUOTE']
        assert_equal '123', ENV['TEST_NUMBER']
        assert_nil ENV['TEST_UNDEFINED']
      end
    end
  end

  test "should load environment variable overload" do
    Dir.mktmpdir do |dir|
      with_modified_env(FOO: '123') do
        Pathname.new(dir).join('.env.overload').write <<-EOT
          FOO=456
        EOT

        cfg = ConfigurationSingleton.new
        cfg.stubs(:app_root).returns(Pathname.new(dir))
        cfg.load_dotenv_files

        assert_equal '456', ENV['FOO']
      end
    end
  end

  test "should load environment variable local overloads" do
    Dir.mktmpdir do |dir|
      environment = "test"
      with_modified_env(FOO: '123') do
        Configuration

        Pathname.new(dir).join(".env.#{environment}.overload").write <<-EOT
          FOO=456
        EOT

        Pathname.new(dir).join(".env.#{environment}.local.overload").write <<-EOT
          FOO=789
        EOT

        cfg = ConfigurationSingleton.new
        cfg.stubs(:app_root).returns(Pathname.new(dir))
        cfg.stubs(:rails_env).returns(environment)
        cfg.load_dotenv_files

        assert_equal '789', ENV['FOO']
      end
    end
  end

  test "rails_env specific env var overloads have precedent over env overloads" do
    Dir.mktmpdir do |dir|
      environment = "test"
      with_modified_env(FOO: '123') do
        Pathname.new(dir).join('.env.overload').write <<-EOT
          FOO=456
        EOT

        Pathname.new(dir).join(".env.#{environment}.overload").write <<-EOT
          FOO=789
        EOT

        cfg = ConfigurationSingleton.new
        cfg.stubs(:app_root).returns(Pathname.new(dir))
        cfg.stubs(:rails_env).returns(environment)
        cfg.load_dotenv_files

        assert_equal '789', ENV['FOO']
      end
    end
  end

  test "should have default bc config root" do
    with_modified_env(no_config_env) do
      assert_equal Pathname.new('/etc/ood/config/apps'), ConfigurationSingleton.new.bc_config_root
    end
  end

  test "can configure bc config root through environment variable" do
    with_modified_env(no_config_env.merge(OOD_BC_APP_CONFIG_ROOT: '/path/to/bc_config')) do
      assert_equal Pathname.new('/path/to/bc_config'), ConfigurationSingleton.new.bc_config_root
    end
  end

  test "can configure bc config root through ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'bc_app_config_root' => '/path/from/file' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s) do
        assert_equal Pathname.new('/path/from/file'), ConfigurationSingleton.new.bc_config_root
      end
    end
  end

  test "should not load external bc configuration by default if not production" do
    refute ConfigurationSingleton.new.load_external_bc_config?
  end

  test "can enable external bc configuration if not production" do
    with_modified_env(OOD_LOAD_EXTERNAL_BC_CONFIG: 'true') do
      assert ConfigurationSingleton.new.load_external_bc_config?
    end
  end

  test "should load external bc configuration by default if production" do
    with_modified_env(RAILS_ENV: 'production') do
      assert ConfigurationSingleton.new.load_external_bc_config?
    end
  end

  test "can disable external bc configuration if production" do
    with_modified_env(RAILS_ENV: 'production', OOD_LOAD_EXTERNAL_BC_CONFIG: 'false') do
      refute ConfigurationSingleton.new.load_external_bc_config?
    end
  end

  test "should have app development disabled by default if sandbox does not exist" do
    Dir.mktmpdir do |dir|
      sandbox = Pathname.new(dir)
      DevRouter.stubs(:base_path).returns(sandbox)
    end
    refute ConfigurationSingleton.new.app_development_enabled?
  end

  test "should have app development enabled by default if sandbox exists" do
    Dir.mktmpdir do |dir|
      sandbox = Pathname.new(dir)
      DevRouter.stubs(:base_path).returns(sandbox)
      assert ConfigurationSingleton.new.app_development_enabled?
    end
  end

  test "can configure whether app development is enabled or disabled" do
    with_modified_env(OOD_APP_DEVELOPMENT: 'true') do
      assert ConfigurationSingleton.new.app_development_enabled?
    end

    with_modified_env(OOD_APP_DEVELOPMENT: 'false') do
      refute ConfigurationSingleton.new.app_development_enabled?
    end
  end

  test "should have app sharing disabled by default" do
    with_modified_env(OOD_APP_SHARING: nil) do
      refute ConfigurationSingleton.new.app_sharing_enabled?
    end
  end

  test "can configure whether app sharing is enabled or disabled" do
    with_modified_env(OOD_APP_SHARING: 'true') do
      assert ConfigurationSingleton.new.app_sharing_enabled?
    end

    with_modified_env(OOD_APP_SHARING: 'false') do
      refute ConfigurationSingleton.new.app_sharing_enabled?
    end
  end

  test "should have default dashboard_dev_docs_url" do
    with_modified_env(no_config_env.merge(OOD_DASHBOARD_DEV_DOCS_URL: nil)) do
      assert_equal "https://go.osu.edu/ood-app-dev", ConfigurationSingleton.new.dashboard_dev_docs_url
    end
  end

  test "can configure dashboard_dev_docs_url through environment variable" do
    with_modified_env(no_config_env.merge(OOD_DASHBOARD_DEV_DOCS_URL: 'https://www.example.com')) do
      assert_equal 'https://www.example.com', ConfigurationSingleton.new.dashboard_dev_docs_url
    end
  end

  test "can configure dashboard_dev_docs_url through ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'dashboard_dev_docs_url' => 'https://docs.from.file' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s) do
        assert_equal 'https://docs.from.file', ConfigurationSingleton.new.dashboard_dev_docs_url
      end
    end
  end

  test "dashboard_dev_docs_url environment variable has precedence over ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'dashboard_dev_docs_url' => 'https://docs.from.file' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_DASHBOARD_DEV_DOCS_URL: 'https://docs.from.env') do
        assert_equal 'https://docs.from.env', ConfigurationSingleton.new.dashboard_dev_docs_url
      end
    end
  end

  test "dashboard_help_custom_url is nil by default" do
    with_modified_env(no_config_env.merge(OOD_DASHBOARD_HELP_CUSTOM_URL: nil)) do
      assert_nil ConfigurationSingleton.new.dashboard_help_custom_url
    end
  end

  test "can configure dashboard_help_custom_url through environment variable" do
    with_modified_env(no_config_env.merge(OOD_DASHBOARD_HELP_CUSTOM_URL: 'https://help.example.com')) do
      assert_equal 'https://help.example.com', ConfigurationSingleton.new.dashboard_help_custom_url
    end
  end

  test "can configure dashboard_help_custom_url through ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'dashboard_help_custom_url' => 'https://help.from.file' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s) do
        assert_equal 'https://help.from.file', ConfigurationSingleton.new.dashboard_help_custom_url
      end
    end
  end

  test "dashboard_help_custom_url environment variable has precedence over ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'dashboard_help_custom_url' => 'https://help.from.file' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_DASHBOARD_HELP_CUSTOM_URL: 'https://help.from.env') do
        assert_equal 'https://help.from.env', ConfigurationSingleton.new.dashboard_help_custom_url
      end
    end
  end
  
  test "dashboard_passwd_url is nil by default" do
    with_modified_env(no_config_env.merge(OOD_DASHBOARD_PASSWD_URL: nil)) do
      assert_nil ConfigurationSingleton.new.dashboard_passwd_url
    end
  end

  test "can configure dashboard_passwd_url through environment variable" do
    with_modified_env(no_config_env.merge(OOD_DASHBOARD_PASSWD_URL: 'https://passwd.example.com')) do
      assert_equal 'https://passwd.example.com', ConfigurationSingleton.new.dashboard_passwd_url
    end
  end

  test "can configure dashboard_passwd_url through ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'dashboard_passwd_url' => 'https://passwd.from.file' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s) do
        assert_equal 'https://passwd.from.file', ConfigurationSingleton.new.dashboard_passwd_url
      end
    end
  end
  
  test "dashboard_passwd_url environment variable has precedence over ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'dashboard_passwd_url' => 'https://passwd.from.file' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_DASHBOARD_PASSWD_URL: 'https://passwd.from.env') do
        assert_equal 'https://passwd.from.env', ConfigurationSingleton.new.dashboard_passwd_url
      end
    end
  end

  test "dashboard_docs_url is nil by default" do
    with_modified_env(no_config_env.merge(OOD_DASHBOARD_DOCS_URL: nil)) do
      assert_nil ConfigurationSingleton.new.dashboard_docs_url
    end
  end

  test "can configure dashboard_docs_url through environment variable" do
    with_modified_env(no_config_env.merge(OOD_DASHBOARD_DOCS_URL: 'https://docs.example.com')) do
      assert_equal 'https://docs.example.com', ConfigurationSingleton.new.dashboard_docs_url
    end
  end

  test "can configure dashboard_docs_url through ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'dashboard_docs_url' => 'https://docs.from.file' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s) do
        assert_equal 'https://docs.from.file', ConfigurationSingleton.new.dashboard_docs_url
      end
    end
  end
  
  test "dashboard_docs_url environment variable has precedence over ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'dashboard_docs_url' => 'https://docs.from.file' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_DASHBOARD_DOCS_URL: 'https://docs.from.env') do
        assert_equal 'https://docs.from.env', ConfigurationSingleton.new.dashboard_docs_url
      end
    end
  end
  
  test "dashboard_2fa_url is nil by default" do
    with_modified_env(no_config_env.merge(OOD_DASHBOARD_2FA_URL: nil)) do
      assert_nil ConfigurationSingleton.new.dashboard_2fa_url
    end
  end

  test "can configure dashboard_2fa_url through environment variable" do
    with_modified_env(no_config_env.merge(OOD_DASHBOARD_2FA_URL: 'https://2fa.example.com')) do
      assert_equal 'https://2fa.example.com', ConfigurationSingleton.new.dashboard_2fa_url
    end
  end

  test "can configure dashboard_2fa_url through ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'dashboard_2fa_url' => 'https://2fa.from.file' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s) do
        assert_equal 'https://2fa.from.file', ConfigurationSingleton.new.dashboard_2fa_url
      end
    end
  end
  
  test "dashboard_2fa_url environment variable has precedence over ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'dashboard_2fa_url' => 'https://2fa.from.file' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_DASHBOARD_2FA_URL: 'https://2fa.from.env') do
        assert_equal 'https://2fa.from.env', ConfigurationSingleton.new.dashboard_2fa_url
      end
    end
  end
  
  test "workflows_enabled is nil when unset" do
    with_modified_env(OOD_WORKFLOWS_ENABLED: nil) do
      assert_nil ConfigurationSingleton.new.workflows_enabled
    end
  end

  test "workflows_enabled can force workflows on or off" do
    with_modified_env(OOD_WORKFLOWS_ENABLED: 'true') do
      assert ConfigurationSingleton.new.workflows_enabled
    end

    with_modified_env(OOD_WORKFLOWS_ENABLED: 'false') do
      refute ConfigurationSingleton.new.workflows_enabled
    end
  end

  test "support_ticket_enabled? is false by default" do
    assert_equal false, ConfigurationSingleton.new.support_ticket_enabled?
  end

  test "support_ticket_enabled? is true when support_ticket_property is defined" do
    target = ConfigurationSingleton.new
    target.stubs(:config).returns({support_ticket: {}})

    assert_equal true, target.support_ticket_enabled?
  end

  test "support_ticket_enabled? is true when support_ticket_property is defined inside a profile" do
    target = ConfigurationSingleton.new
    target.stubs(:config).returns({profiles: {test: {support_ticket: {}}}})

    assert_equal true, target.support_ticket_enabled?
  end

  test "should have default dataroot under app if not production" do
    assert_equal Rails.root.join("data"), ConfigurationSingleton.new.dataroot
  end

  test "should have default dataroot under home dir if production" do
    with_modified_env(RAILS_ENV: 'production', OOD_DATAROOT: nil) do
      assert_equal Pathname.new('~/ondemand/data/sys/dashboard').expand_path, ConfigurationSingleton.new.dataroot
    end
  end

  test "can configure full path of dataroot" do
    with_modified_env(OOD_DATAROOT: '/path/to/dataroot') do
      assert_equal Pathname.new('/path/to/dataroot'), ConfigurationSingleton.new.dataroot
    end
  end

  test "can configure portal component of dataroot if production" do
    with_modified_env(RAILS_ENV: 'production', OOD_DATAROOT: nil, OOD_PORTAL: 'MY_PORTAL') do
      assert_equal Pathname.new('~/MY_PORTAL/data/sys/dashboard').expand_path, ConfigurationSingleton.new.dataroot
    end
  end

  test "can configure app token component of dataroot if production" do
    with_modified_env(RAILS_ENV: 'production', APP_TOKEN: 'MY/APP/TOKEN', OOD_DATAROOT: nil) do
      assert_equal Pathname.new('~/ondemand/data/MY/APP/TOKEN').expand_path, ConfigurationSingleton.new.dataroot
    end
  end

  test "default value for user_settings_file" do
    with_modified_env(OOD_PORTAL: nil) do
      assert_equal Pathname.new('~/.config/ondemand/settings.yml').expand_path.to_s, ConfigurationSingleton.new.user_settings_file
    end
  end

  test "user_settings_file uses OOD_PORTAL" do
    with_modified_env(OOD_PORTAL: 'my_portal') do
      assert_equal Pathname.new('~/.config/my_portal/settings.yml').expand_path.to_s, ConfigurationSingleton.new.user_settings_file
    end
  end

  test "should have default portal" do
    with_modified_env(no_config_env.merge(OOD_PORTAL: nil)) do
      assert_equal 'ondemand', ConfigurationSingleton.new.portal
    end
  end

  test "can configure portal through environment variable" do
    with_modified_env(no_config_env.merge(OOD_PORTAL: 'my_portal')) do
      assert_equal 'my_portal', ConfigurationSingleton.new.portal
    end
  end

  test "can configure portal through ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'portal' => 'portal_from_file' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_PORTAL: nil) do
        assert_equal 'portal_from_file', ConfigurationSingleton.new.portal
      end
    end
  end
  
  test "portal environment variable has precedence over ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'portal' => 'portal_from_file' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_PORTAL: 'portal_from_env') do
        assert_equal 'portal_from_env', ConfigurationSingleton.new.portal
      end
    end
  end
  
  test "should have default locale" do
    with_modified_env(no_config_env.merge(OOD_LOCALE: nil)) do
      assert_equal :en, ConfigurationSingleton.new.locale
    end
  end

  test "can configure locale through environment variable" do
    with_modified_env(no_config_env.merge(OOD_LOCALE: 'es')) do
      assert_equal :es, ConfigurationSingleton.new.locale
    end
  end

  test "can configure locale through ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'locale' => 'fr' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_LOCALE: nil) do
        assert_equal :fr, ConfigurationSingleton.new.locale
      end
    end
  end
  
  test "locale environment variable has precedence over ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'locale' => 'fr' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_LOCALE: 'de') do
        assert_equal :de, ConfigurationSingleton.new.locale
      end
    end
  end

  test "should have default locales_root" do
    with_modified_env(no_config_env.merge(OOD_LOCALES_ROOT: nil)) do
      assert_equal '/etc/ood/config/locales', ConfigurationSingleton.new.locales_root
    end
  end

  test "can configure locales_root through environment variable" do
    with_modified_env(no_config_env.merge(OOD_LOCALES_ROOT: '/custom/locales')) do
      assert_equal '/custom/locales', ConfigurationSingleton.new.locales_root
    end
  end

  test "can configure locales_root through ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'locales_root' => '/locales/from/file' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_LOCALES_ROOT: nil) do
        assert_equal '/locales/from/file', ConfigurationSingleton.new.locales_root
      end
    end
  end

  test "locales_root environment variable has precedence over ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'locales_root' => '/locales/from/file' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_LOCALES_ROOT: '/locales/from/env') do
        assert_equal '/locales/from/env', ConfigurationSingleton.new.locales_root
      end
    end
  end
  
  test "quota_paths correctly parses OOD_QUOTA_PATH" do
    with_modified_env(no_config_env.merge(OOD_QUOTA_PATH: '/path_a/quota.json:/path_b/quota.json')) do
      assert_equal ['/path_a/quota.json', '/path_b/quota.json'], ConfigurationSingleton.new.quota_paths
    end

    with_modified_env(no_config_env.merge(OOD_QUOTA_PATH: 'https://example.com/quota.json:ftp://path_b/quota.json')) do
      assert_equal ['https://example.com/quota.json', 'ftp://path_b/quota.json'], ConfigurationSingleton.new.quota_paths
    end
  end

  test "quota_paths can be configured through ondemand.d as an array" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'quota_path' => ['/path_from/file_a.json', '/path_from/file_b.json'] }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s) do
        assert_equal ['/path_from/file_a.json', '/path_from/file_b.json'], ConfigurationSingleton.new.quota_paths
      end
    end
  end

  test "quota_paths can be configured through ondemand.d as a colon delimited string" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'quota_path' => '/path_from/file_a.json:https://example.com/quota.json' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s) do
        assert_equal ['/path_from/file_a.json', 'https://example.com/quota.json'], ConfigurationSingleton.new.quota_paths
      end
    end
  end

  test "quota_paths environment variable has precedence over ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'quota_path' => ['/path_from/file.json'] }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_QUOTA_PATH: '/path_from/env.json') do
        assert_equal ['/path_from/env.json'], ConfigurationSingleton.new.quota_paths
      end
    end
  end

  test "quota_threshold can be configured through environment variable" do
    with_modified_env(no_config_env.merge(OOD_QUOTA_THRESHOLD: '0.80')) do
      assert_equal 0.80, ConfigurationSingleton.new.quota_threshold
    end
  end

  test "quota_threshold can be configured through ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'quota_threshold' => 0.75 }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s) do
        assert_equal 0.75, ConfigurationSingleton.new.quota_threshold
      end
    end
  end

  test "quota_threshold environment variable has precedence over ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'quota_threshold' => 0.75 }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_QUOTA_THRESHOLD: '0.50') do
        assert_equal 0.50, ConfigurationSingleton.new.quota_threshold
      end
    end
  end
  
  test "balance_paths correctly parses OOD_BALANCE_PATH" do
    with_modified_env(no_config_env.merge(OOD_BALANCE_PATH: '/path_a/balance.json:/path_b/balance.json')) do
      assert_equal ['/path_a/balance.json', '/path_b/balance.json'], ConfigurationSingleton.new.balance_paths
    end

    with_modified_env(no_config_env.merge(OOD_BALANCE_PATH: 'https://example.com/balance.json:ftp://path_b/balance.json')) do
      assert_equal ['https://example.com/balance.json', 'ftp://path_b/balance.json'], ConfigurationSingleton.new.balance_paths
    end
  end
  
  test "balance_paths can be configured through ondemand.d as an array" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'balance_path' => ['/path_from/file_a.json', '/path_from/file_b.json'] }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_BALANCE_PATH: nil) do
        assert_equal ['/path_from/file_a.json', '/path_from/file_b.json'], ConfigurationSingleton.new.balance_paths
      end
    end
  end

  test "balance_paths can be configured through ondemand.d as a colon delimited string" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'balance_path' => '/path_from/file_a.json:https://example.com/balance.json' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_BALANCE_PATH: nil) do
        assert_equal ['/path_from/file_a.json', 'https://example.com/balance.json'], ConfigurationSingleton.new.balance_paths
      end
    end
  end

  test "balance_paths environment variable has precedence over ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'balance_path' => ['/path_from/file.json'] }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_BALANCE_PATH: '/path_from/env.json') do
        assert_equal ['/path_from/env.json'], ConfigurationSingleton.new.balance_paths
      end
    end
  end

  test "balance_threshold can be configured through environment variable" do
    with_modified_env(no_config_env.merge(OOD_BALANCE_THRESHOLD: '0.80')) do
      assert_equal 0.80, ConfigurationSingleton.new.balance_threshold
    end
  end

  test "balance_threshold can be configured through ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'balance_threshold' => 0.75 }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_BALANCE_THRESHOLD: nil) do
        assert_equal 0.75, ConfigurationSingleton.new.balance_threshold
      end
    end
  end

  test "balance_threshold environment variable has precedence over ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'balance_threshold' => 0.75 }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_BALANCE_THRESHOLD: '0.50') do
        assert_equal 0.50, ConfigurationSingleton.new.balance_threshold
      end
    end
  end
  
  test "xdmod_host is nil by default" do
    with_modified_env(no_config_env.merge(OOD_XDMOD_HOST: nil)) do
      assert_nil ConfigurationSingleton.new.xdmod_host
    end
  end

  test "can configure xdmod_host through environment variable" do
    with_modified_env(no_config_env.merge(OOD_XDMOD_HOST: 'https://xdmod.example.com')) do
      assert_equal 'https://xdmod.example.com', ConfigurationSingleton.new.xdmod_host
    end
  end

  test "can configure xdmod_host through ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'xdmod_host' => 'https://xdmod.from.file' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s) do
        assert_equal 'https://xdmod.from.file', ConfigurationSingleton.new.xdmod_host
      end
    end
  end
  
  test "xdmod_host environment variable has precedence over ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'xdmod_host' => 'https://xdmod.from.file' }.to_yaml)
      end
      
      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_XDMOD_HOST: 'https://xdmod.from.env') do
        assert_equal 'https://xdmod.from.env', ConfigurationSingleton.new.xdmod_host
      end
    end
  end
  
  test "shared_projects_root defaults to an empty list" do
    with_modified_env(no_config_env.merge(OOD_SHARED_PROJECT_PATH: nil)) do
      assert_equal [], ConfigurationSingleton.new.shared_projects_root
    end
  end

  test "shared_projects_root correctly parses OOD_SHARED_PROJECT_PATH" do
    with_modified_env(no_config_env.merge(OOD_SHARED_PROJECT_PATH: '/path_a:/path_b')) do
      assert_equal [Pathname.new('/path_a'), Pathname.new('/path_b')], ConfigurationSingleton.new.shared_projects_root
    end
  end

  test "shared_projects_root can be configured through ondemand.d as an array" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'shared_project_path' => ['/path_from/file_a', '/path_from/file_b'] }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_SHARED_PROJECT_PATH: nil) do
        assert_equal [Pathname.new('/path_from/file_a'), Pathname.new('/path_from/file_b')], ConfigurationSingleton.new.shared_projects_root
      end
    end
  end

  test "shared_projects_root can be configured through ondemand.d as a colon delimited string" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'shared_project_path' => '/path_from/file_a:/path_from/file_b' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_SHARED_PROJECT_PATH: nil) do
        assert_equal [Pathname.new('/path_from/file_a'), Pathname.new('/path_from/file_b')], ConfigurationSingleton.new.shared_projects_root
      end
    end
  end

  test "shared_projects_root environment variable has precedence over ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'shared_project_path' => ['/path_from/file'] }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_SHARED_PROJECT_PATH: '/path_from/env') do
        assert_equal [Pathname.new('/path_from/env')], ConfigurationSingleton.new.shared_projects_root
      end
    end
  end

  test "native_vnc_login_host is nil by default" do
    with_modified_env(no_config_env.merge(OOD_NATIVE_VNC_LOGIN_HOST: nil)) do
      assert_nil ConfigurationSingleton.new.native_vnc_login_host
    end
  end

  test "can configure native_vnc_login_host through environment variable" do
    with_modified_env(no_config_env.merge(OOD_NATIVE_VNC_LOGIN_HOST: 'owens.osc.edu')) do
      assert_equal 'owens.osc.edu', ConfigurationSingleton.new.native_vnc_login_host
    end
  end

  test "can configure native_vnc_login_host through ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'native_vnc_login_host' => 'host.from.file' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s) do
        assert_equal 'host.from.file', ConfigurationSingleton.new.native_vnc_login_host
      end
    end
  end
  
  test "native_vnc_login_host environment variable has precedence over ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'native_vnc_login_host' => 'host.from.file' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_NATIVE_VNC_LOGIN_HOST: 'host.from.env') do
        assert_equal 'host.from.env', ConfigurationSingleton.new.native_vnc_login_host
      end
    end
  end

  test "allowlist_paths defaults to an empty list" do
    with_modified_env(no_config_env.merge(OOD_ALLOWLIST_PATH: nil)) do
      assert_equal [], ConfigurationSingleton.new.allowlist_paths
    end
  end

  test "allowlist_paths correctly parses OOD_ALLOWLIST_PATH" do
    with_modified_env(no_config_env.merge(OOD_ALLOWLIST_PATH: '/path_a:/path_b')) do
      assert_equal [Pathname.new('/path_a'), Pathname.new('/path_b')], ConfigurationSingleton.new.allowlist_paths
    end
  end

  test "allowlist_paths can be configured through ondemand.d as an array" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'allowlist_path' => ['/path_from/file_a', '/path_from/file_b'] }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_ALLOWLIST_PATH: nil) do
        assert_equal [Pathname.new('/path_from/file_a'), Pathname.new('/path_from/file_b')], ConfigurationSingleton.new.allowlist_paths
      end
    end
  end

  test "allowlist_paths can be configured through ondemand.d as a colon delimited string" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'allowlist_path' => '/path_from/file_a:/path_from/file_b' }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_ALLOWLIST_PATH: nil) do
        assert_equal [Pathname.new('/path_from/file_a'), Pathname.new('/path_from/file_b')], ConfigurationSingleton.new.allowlist_paths
      end
    end
  end

  test "allowlist_paths environment variable has precedence over ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'allowlist_path' => ['/path_from/file'] }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_ALLOWLIST_PATH: '/path_from/env') do
        assert_equal [Pathname.new('/path_from/env')], ConfigurationSingleton.new.allowlist_paths
      end
    end
  end
  
  test "open_apps_in_new_window environment variable has precedence over ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'open_apps_in_new_window' => false }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_OPEN_APPS_IN_NEW_WINDOW: 'true') do
        c = ConfigurationSingleton.new
        assert_equal true, c.open_apps_in_new_window
        assert_equal true, c.open_apps_in_new_window?
      end
    end
  end
  
  test "open_apps_in_new_window is true by default" do
    with_modified_env(no_config_env.merge(OOD_OPEN_APPS_IN_NEW_WINDOW: nil)) do
      c = ConfigurationSingleton.new
      assert_equal true, c.open_apps_in_new_window
      assert_equal true, c.open_apps_in_new_window?
    end
  end

  test "can configure open_apps_in_new_window through environment variable" do
    with_modified_env(no_config_env.merge(OOD_OPEN_APPS_IN_NEW_WINDOW: 'false')) do
      c = ConfigurationSingleton.new
      assert_equal false, c.open_apps_in_new_window
      assert_equal false, c.open_apps_in_new_window?
    end
  end

  test "can configure open_apps_in_new_window through ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'open_apps_in_new_window' => false }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_OPEN_APPS_IN_NEW_WINDOW: nil) do
        c = ConfigurationSingleton.new
        assert_equal false, c.open_apps_in_new_window
        assert_equal false, c.open_apps_in_new_window?
      end
    end
  end

  test "does not throw error when it can't read config files" do
    with_modified_env(OOD_CONFIG_FILE: "/dev/null", OOD_CONFIG_D_DIRECTORY: "/dev/null") do
      assert_equal ConfigurationSingleton.new.files_enable_shell_button, true
      assert_equal ConfigurationSingleton.new.send(:config), {}
    end
  end

  test "hides app version by default" do
    with_modified_env(OOD_CONFIG_FILE: "/dev/null", OOD_CONFIG_D_DIRECTORY: "/dev/null", OOD_HIDE_APP_VERSION: nil) do
      assert_equal ConfigurationSingleton.new.hide_app_version?, true
    end
  end

  test "does not read .bak files" do
    with_modified_env(config_fixtures) do
      cfg = ConfigurationSingleton.new.send(:config)
      assert_nil cfg[:key_in_bak_file]
    end
  end

  test "reads yaml with an a files" do
    with_modified_env(config_fixtures) do
      cfg = ConfigurationSingleton.new.send(:config)
      assert_equal 'I got read!', cfg[:key_from_yaml_file]
    end
  end

  test "reads arbitrary keys" do
    with_modified_env(config_fixtures) do
      cfg = ConfigurationSingleton.new.send(:config)
      assert_equal 'test_value', cfg[:test_key]
      assert_equal ['one', 'two', 'three'], cfg[:test_array]
      assert_equal 'some_value', cfg[:test_hash][:some_key]
      assert_equal ['four', 'five', 'six'], cfg[:test_hash][:another_array]
    end
  end

  test "reads from good erb file" do
    with_modified_env(config_fixtures) do
      cfg = ConfigurationSingleton.new.send(:config)
      assert_equal 42, cfg[:the_erb_answer]
    end
  end

  test "supports YAML anchors and aliases" do
    with_modified_env({ OOD_CONFIG_D_DIRECTORY: "#{Rails.root}/test/fixtures/config/anchors_aliases" }) do
      cfg = ConfigurationSingleton.new.send(:config)
      assert_equal 'single_value', cfg[:single_original]
      assert_equal 'single_value', cfg[:single_with_alias]

      expect_hash = {key_one: "hash_one", key_two: "hash_two"}
      assert_equal expect_hash, cfg[:hash_original]
      assert_equal expect_hash, cfg[:hash_with_alias]
    end
  end

  test "logs read and parse errors" do
    with_modified_env(config_fixtures) do
      bad_erb_rex = /bad_erb.yml.erb because of error undefined local variable or method [`']wont_find_this_functon/
      bad_yml_rex = /not_good_yml.yml because of error \(<unknown>\): did not find expected '-' indicator while parsing a block collection at line 2 column 3/
      $stderr.expects(:puts).with(regexp_matches(bad_erb_rex)).at_least_once
      $stderr.expects(:puts).with(regexp_matches(bad_yml_rex)).at_least_once
      ConfigurationSingleton.new.send(:config)
    end
  end

  test "files_enable_shell_button returns true by default" do
    cfg = ConfigurationSingleton.new 
    assert_equal true, cfg.files_enable_shell_button
  end

  test "files_enable_shell_button returns false when set" do
    cfg = ConfigurationSingleton.new 
    cfg.stubs(:config).returns({files_enable_shell_button: false})
    assert_equal false, cfg.files_enable_shell_button
  end

  test 'boolean configs have correct default' do
    c = ConfigurationSingleton.new
    env = c.boolean_configs.take(5).each_with_object(no_config_env.dup) do |(config, _), hsh|
      hsh["OOD_#{config.upcase}"] = nil
    end

    with_modified_env(env) do
      c.boolean_configs.take(5).each do |config, default|
        assert_equal default, c.send(config), "#{config} should have been #{default} through the default value."
      end
    end
  end

  test 'dashboard support URL defaults to nil' do
    with_modified_env(no_config_env.merge(OOD_DASHBOARD_SUPPORT_URL: nil)) do
      assert_nil ConfigurationSingleton.new.dashboard_support_url
    end
  end

  test 'dashboard support URL reads ondemand.d configuration and honors environment override' do
    Dir.mktmpdir do |dir|
      File.write("#{dir}/support.yml", { 'dashboard_support_url' => '/configured-support' }.to_yaml)

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir, OOD_DASHBOARD_SUPPORT_URL: nil) do
        config = ConfigurationSingleton.new
        assert_equal '/configured-support', config.dashboard_support_url

        with_modified_env(OOD_DASHBOARD_SUPPORT_URL: '/environment-support') do
          assert_equal '/environment-support', config.dashboard_support_url
        end
      end
    end
  end

  test 'string configs have correct default' do
    c = ConfigurationSingleton.new
    env = c.string_configs.take(5).each_with_object(no_config_env.dup) do |(config, _), hsh|
      hsh["OOD_#{config.upcase}"] = nil
    end

    with_modified_env(env) do
      c.string_configs.take(5).each do |config, default|
        if default.nil?
          # assert_equal on nil is deprecated
          assert_nil c.send(config), "#{config} should have been nil through the default value."
        else
          assert_equal default, c.send(config), "#{config} should have been #{default} through the default value."
        end
      end
    end
  end

  test 'boolean configs respond to env variables' do
    c = ConfigurationSingleton.new

    c.boolean_configs.take(5).each do |config, default|
      env_var = "OOD_#{config.upcase}"
      with_modified_env(no_config_env.merge({ env_var => (!default).to_s })) do
        assert_equal !default, c.send(config), "#{config} should have responded to ENV['#{env_var}']=#{ENV[env_var]}."
      end
    end
  end

  test 'string configs respond to env variables' do
    c = ConfigurationSingleton.new

    c.string_configs.take(5).each do |config, _|
      env_var = "OOD_#{config.upcase}"
      other_string = 'some other string that can never be a real value 2073423rnabsdf0y3b4123kbasdoifgadf'
      with_modified_env(no_config_env.merge({ env_var => other_string })) do
        assert_equal other_string, c.send(config), "#{config} should have responded to ENV['#{env_var}']=#{ENV[env_var]}."
      end
    end
  end

  test 'dynamic configs respond config files' do
    Dir.mktmpdir do |dir|
      with_modified_env({ OOD_CONFIG_D_DIRECTORY: dir.to_s }) do
        # write !defaults out
        other_string = 'another random string asdfn31-ndf12nadsnfsad[nf-5t2fwnasdfm'
        File.open("#{dir}/config.yml", 'w+') do |file|
          cfg = ConfigurationSingleton.new.boolean_configs.take(5).each_with_object({}) do |(config, default), hsh|
            hsh[config.to_s] = !default
          end.merge(
            ConfigurationSingleton.new.string_configs.take(5).each_with_object({}) do |(config, _), hsh|
              hsh[config.to_s] = other_string
            end
          )
          file.write(cfg.to_yaml)
        end

        c = ConfigurationSingleton.new
        c.boolean_configs.take(5).each do |config, default|
          assert_equal !default, c.send(config), "#{config} should have been #{!default} through a fixture file."
        end
        c.string_configs.take(5).each do |config, _|
          assert_equal other_string, c.send(config), "#{config} should have been #{other_string} through a fixture file."
        end
      end
    end
  end

  test 'env variables have precedence in dynamic configs' do
    other_string = 'string in env variable'
    env = ConfigurationSingleton.new.boolean_configs.take(5).map do |config, default|
      ["OOD_#{config.upcase}", default.to_s]
    end.concat(
      ConfigurationSingleton.new.string_configs.take(5).map do |config, _|
        ["OOD_#{config.upcase}", other_string]
      end
    ).compact.to_h

    with_modified_env(config_fixtures.merge(env)) do
      c = ConfigurationSingleton.new
      c.boolean_configs.take(5).each do |config, default|
        env_var = "OOD_#{config.upcase}"
        assert_equal default, c.send(config), "#{config} should have responded to ENV['#{env_var}']=#{ENV[env_var]}."
      end
      c.string_configs.take(5).each do |config, _|
        assert_equal 'string in env variable', c.send(config), "#{config} should have been 'string in env variable'."
      end
    end

    # just to be sure, let's assert the opposite with a different env
    with_modified_env(config_fixtures) do
      c = ConfigurationSingleton.new
      c.boolean_configs.take(5).each do |config, default|
        assert_equal !default, c.send(config), "#{config} should have been #{!default} through a fixture file."
      end
      c.string_configs.take(5).each do |config, _|
        assert_equal 'string from file', c.send(config), "#{config} should have been 'string from file' through a fixture file."
      end
    end
  end

  test 'config files are sorted by name' do
    Dir.mktmpdir do |dir|
      with_modified_env({ OOD_CONFIG_D_DIRECTORY: dir.to_s }) do
        a_config = { 'nav_categories' => ['AAA', 'BBB'] }
        z_config = { 'nav_categories' => ['YYY', 'ZZZ'] }

        File.open("#{dir}/a_config.yml", 'w+') { |f| f.write(a_config.to_yaml) }
        File.open("#{dir}/z_config.yml", 'w+') { |f| f.write(z_config.to_yaml) }

        config = ConfigurationSingleton.new.config
        nav = config.fetch(:nav_categories)

        # z_config has overwritten a_config
        assert_equal(['YYY', 'ZZZ'], nav)
      end
    end
  end

  test 'config files are sorted by name with numbers' do
    Dir.mktmpdir do |dir|
      with_modified_env({ OOD_CONFIG_D_DIRECTORY: dir.to_s }) do
        zero_config = { 'nav_categories' => ['AAA', 'BBB'] }
        one_config = { 'nav_categories' => ['YYY', 'ZZZ'] }

        File.open("#{dir}/00_config.yml", 'w+') { |f| f.write(zero_config.to_yaml) }
        File.open("#{dir}/01_config.yml", 'w+') { |f| f.write(one_config.to_yaml) }

        config = ConfigurationSingleton.new.config
        nav = config.fetch(:nav_categories)

        # z_config has overwritten a_config
        assert_equal(['YYY', 'ZZZ'], nav)
      end
    end
  end

  test "ood_bc_card_time is 7 by default" do
    with_modified_env(no_config_env.merge(OOD_BC_CARD_TIME: nil)) do
      assert_equal 7, ConfigurationSingleton.new.ood_bc_card_time
    end
  end

  test "can configure ood_bc_card_time through environment variable" do
    with_modified_env(no_config_env.merge(OOD_BC_CARD_TIME: '14')) do
      assert_equal 14, ConfigurationSingleton.new.ood_bc_card_time
    end
  end

  test "can configure ood_bc_card_time through ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'bc_card_time' => 21 }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_BC_CARD_TIME: nil) do
        assert_equal 21, ConfigurationSingleton.new.ood_bc_card_time
      end
    end
  end

  test "ood_bc_card_time environment variable has precedence over ondemand.d" do
    Dir.mktmpdir do |dir|
      File.open("#{dir}/config.yml", 'w+') do |file|
        file.write({ 'bc_card_time' => 21 }.to_yaml)
      end

      with_modified_env(OOD_CONFIG_D_DIRECTORY: dir.to_s, OOD_BC_CARD_TIME: '14') do
        assert_equal 14, ConfigurationSingleton.new.ood_bc_card_time
      end
    end
  end

  test "ood_bc_card_time returns 7 for invalid non-numeric values" do
    with_modified_env(no_config_env.merge(OOD_BC_CARD_TIME: 'abc')) do
      assert_equal 7, ConfigurationSingleton.new.ood_bc_card_time
    end
  end

  test "ood_bc_card_time returns 0 for negative values" do
    with_modified_env(no_config_env.merge(OOD_BC_CARD_TIME: '-3')) do
      assert_equal 0, ConfigurationSingleton.new.ood_bc_card_time
    end
  end

  test "bc_sessions_poll_delay default value" do
    assert_equal(10_000, ConfigurationSingleton.new.bc_sessions_poll_delay)
  end

  test "bc_sessions_poll_delay reads value from environment" do
    with_modified_env('POLL_DELAY': '20000') do
      assert_equal(20_000, ConfigurationSingleton.new.bc_sessions_poll_delay)
    end
  end

  test 'bc_sessions_poll_delay reads from config' do
    Dir.mktmpdir do |dir|
      with_modified_env({ OOD_CONFIG_D_DIRECTORY: dir.to_s }) do
        sessions_config = { 'bc_sessions_poll_delay' => '99999' }
        File.open("#{dir}/sessions_config.yml", 'w+') { |f| f.write(sessions_config.to_yaml) }

        assert_equal(99_999, ConfigurationSingleton.new.bc_sessions_poll_delay)
      end
    end
  end

  test "bc_sessions_poll_delay minimum value is 10_000" do
    with_modified_env('POLL_DELAY': '100') do
      assert_equal(10_000, ConfigurationSingleton.new.bc_sessions_poll_delay)
    end
  end

  test "bc_sessions_poll_delay respnods to new environment variable" do
    with_modified_env('OOD_BC_SESSIONS_POLL_DELAY': '30000') do
      assert_equal(30_000, ConfigurationSingleton.new.bc_sessions_poll_delay)
    end
  end

  test "bc_sessions_poll_delay's new variable has precedence over the old" do
    with_modified_env('OOD_BC_SESSIONS_POLL_DELAY': '30000', POLL_DELAY: '40000') do
      assert_equal(30_000, ConfigurationSingleton.new.bc_sessions_poll_delay)
    end
  end

  test "rails_env_production? should return true if production environment" do
    with_modified_env(RAILS_ENV: 'production') do
      assert ConfigurationSingleton.new.rails_env_production?
    end
  end

  test "rails_env_production? should return false if development or test environment" do
    with_modified_env(RAILS_ENV: 'development') do
      refute ConfigurationSingleton.new.rails_env_production?
    end

    with_modified_env(RAILS_ENV: 'test') do
      refute ConfigurationSingleton.new.rails_env_production?
    end
  end

  test "nsf_access_events_widget_enabled? is false when widget is not in dashboard layout" do
    with_modified_env(no_config_env) do
      cfg = ConfigurationSingleton.new
      refute cfg.nsf_access_events_widget_enabled?
      refute_includes cfg.connect_sources, 'support.access-ci.org'
    end
  end

  test "nsf_access_events_widget_enabled? is true when widget is in dashboard layout" do
    Dir.mktmpdir do |dir|
      with_modified_env({ OOD_CONFIG_D_DIRECTORY: dir.to_s }) do
        File.open("#{dir}/layout.yml", 'w+') do |f|
          f.write({
            'dashboard_layout' => {
              'rows' => [
                { 'columns' => [{ 'width' => 12, 'widgets' => ['nsf_access_events'] }] }
              ]
            }
          }.to_yaml)
        end

        assert ConfigurationSingleton.new.nsf_access_events_widget_enabled?
      end
    end
  end

  test "nsf_access_events_widget_enabled? is true when widget is in a profile dashboard layout" do
    Dir.mktmpdir do |dir|
      with_modified_env({ OOD_CONFIG_D_DIRECTORY: dir.to_s }) do
        File.open("#{dir}/layout.yml", 'w+') do |f|
          f.write({
            'profiles' => {
              'team1' => {
                'dashboard_layout' => {
                  'rows' => [
                    { 'columns' => [{ 'width' => 12, 'widgets' => ['motd', 'nsf_access_events'] }] }
                  ]
                }
              }
            }
          }.to_yaml)
        end

        assert ConfigurationSingleton.new.nsf_access_events_widget_enabled?
      end
    end
  end

  test "connect_sources includes nsf_access_events hostname when widget is enabled" do
    Dir.mktmpdir do |dir|
      with_modified_env({ OOD_CONFIG_D_DIRECTORY: dir.to_s }) do
        File.open("#{dir}/layout.yml", 'w+') do |f|
          f.write({
            'dashboard_layout' => {
              'rows' => [
                { 'columns' => [{ 'width' => 12, 'widgets' => ['nsf_access_events'] }] }
              ]
            }
          }.to_yaml)
        end

        sources = ConfigurationSingleton.new.connect_sources
        assert_includes sources, :self
        assert_includes sources, 'support.access-ci.org'
        refute_includes sources, 'https://support.access-ci.org/api/2.1/events'
      end
    end
  end

  test "connect_sources uses configured nsf_access_events hostname" do
    Dir.mktmpdir do |dir|
      with_modified_env({
        OOD_CONFIG_D_DIRECTORY:      dir.to_s,
        OOD_NSF_ACCESS_EVENTS_URL: 'https://events.example.org/api/2.1/events'
      }) do
        File.open("#{dir}/layout.yml", 'w+') do |f|
          f.write({
            'dashboard_layout' => {
              'rows' => [
                { 'columns' => [{ 'width' => 12, 'widgets' => ['nsf_access_events'] }] }
              ]
            }
          }.to_yaml)
        end

        sources = ConfigurationSingleton.new.connect_sources
        assert_includes sources, 'events.example.org'
        refute_includes sources, 'support.access-ci.org'
      end
    end
  end

  test "nsf_access_announcements_widget_enabled? is false when widget is not in dashboard layout" do
    with_modified_env(no_config_env) do
      cfg = ConfigurationSingleton.new
      refute cfg.nsf_access_announcements_widget_enabled?
    end
  end
  
  test "nsf_access_announcements_widget_enabled? is true when widget is in dashboard layout" do
    Dir.mktmpdir do |dir|
      with_modified_env({ OOD_CONFIG_D_DIRECTORY: dir.to_s }) do
        File.open("#{dir}/layout.yml", 'w+') do |f|
          f.write({
            'dashboard_layout' => {
              'rows' => [
                { 'columns' => [{ 'width' => 12, 'widgets' => ['nsf_access_announcements'] }] }
              ]
            }
          }.to_yaml)
        end
  
        assert ConfigurationSingleton.new.nsf_access_announcements_widget_enabled?
      end
    end
  end
  
  test "nsf_access_announcements_widget_enabled? is true when widget is in a profile dashboard layout" do
    Dir.mktmpdir do |dir|
      with_modified_env({ OOD_CONFIG_D_DIRECTORY: dir.to_s }) do
        File.open("#{dir}/layout.yml", 'w+') do |f|
          f.write({
            'profiles' => {
              'team1' => {
                'dashboard_layout' => {
                  'rows' => [
                    { 'columns' => [{ 'width' => 12, 'widgets' => ['motd', 'nsf_access_announcements'] }] }
                  ]
                }
              }
            }
          }.to_yaml)
        end
  
        assert ConfigurationSingleton.new.nsf_access_announcements_widget_enabled?
      end
    end
  end
  
  test "connect_sources includes nsf_access_announcements hostname when widget is enabled" do
    Dir.mktmpdir do |dir|
      with_modified_env({ OOD_CONFIG_D_DIRECTORY: dir.to_s }) do
        File.open("#{dir}/layout.yml", 'w+') do |f|
          f.write({
            'dashboard_layout' => {
              'rows' => [
                { 'columns' => [{ 'width' => 12, 'widgets' => ['nsf_access_announcements'] }] }
              ]
            }
          }.to_yaml)
        end
  
        sources = ConfigurationSingleton.new.connect_sources
        assert_includes sources, :self
        assert_includes sources, 'support.access-ci.org'
        refute_includes sources, 'https://support.access-ci.org/api/2.2/announcements'
      end
    end
  end
  
  test "connect_sources uses configured nsf_access_announcements hostname" do
    Dir.mktmpdir do |dir|
      with_modified_env({
        OOD_CONFIG_D_DIRECTORY:           dir.to_s,
        OOD_NSF_ACCESS_ANNOUNCEMENTS_URL: 'https://announcements.example.org/api/2.2/announcements'
      }) do
        File.open("#{dir}/layout.yml", 'w+') do |f|
          f.write({
            'dashboard_layout' => {
              'rows' => [
                { 'columns' => [{ 'width' => 12, 'widgets' => ['nsf_access_announcements'] }] }
              ]
            }
          }.to_yaml)
        end
  
        sources = ConfigurationSingleton.new.connect_sources
        assert_includes sources, 'announcements.example.org'
        refute_includes sources, 'support.access-ci.org'
      end
    end
  end
  
  test "nsf_access_outages_widget_enabled? is false when widget is not in dashboard layout" do
    with_modified_env(no_config_env) do
      cfg = ConfigurationSingleton.new
      refute cfg.nsf_access_outages_widget_enabled?
    end
  end

  test "nsf_access_outages_widget_enabled? is true when widget is in dashboard layout" do
    Dir.mktmpdir do |dir|
      with_modified_env({ OOD_CONFIG_D_DIRECTORY: dir.to_s }) do
        File.open("#{dir}/layout.yml", 'w+') do |f|
          f.write({
            'dashboard_layout' => {
              'rows' => [
                { 'columns' => [{ 'width' => 12, 'widgets' => ['nsf_access_outages'] }] }
              ]
            }
          }.to_yaml)
        end

        assert ConfigurationSingleton.new.nsf_access_outages_widget_enabled?
      end
    end
  end

  test "nsf_access_outages_widget_enabled? is true when widget is in a profile dashboard layout" do
    Dir.mktmpdir do |dir|
      with_modified_env({ OOD_CONFIG_D_DIRECTORY: dir.to_s }) do
        File.open("#{dir}/layout.yml", 'w+') do |f|
          f.write({
            'profiles' => {
              'team1' => {
                'dashboard_layout' => {
                  'rows' => [
                    { 'columns' => [{ 'width' => 12, 'widgets' => ['motd', 'nsf_access_outages'] }] }
                  ]
                }
              }
            }
          }.to_yaml)
        end

        assert ConfigurationSingleton.new.nsf_access_outages_widget_enabled?
      end
    end
  end

  test "connect_sources includes nsf_access_outages hostname when widget is enabled" do
    Dir.mktmpdir do |dir|
      with_modified_env({ OOD_CONFIG_D_DIRECTORY: dir.to_s }) do
        File.open("#{dir}/layout.yml", 'w+') do |f|
          f.write({
            'dashboard_layout' => {
              'rows' => [
                { 'columns' => [{ 'width' => 12, 'widgets' => ['nsf_access_outages'] }] }
              ]
            }
          }.to_yaml)
        end

        sources = ConfigurationSingleton.new.connect_sources
        assert_includes sources, :self
        assert_includes sources, 'operations-api.access-ci.org'
        refute_includes sources, 'https://operations-api.access-ci.org/wh2/news/v1/affiliation/access-ci.org/current_outages/'
      end
    end
  end

  test "connect_sources uses configured nsf_access_outages hostname" do
    Dir.mktmpdir do |dir|
      with_modified_env({
        OOD_CONFIG_D_DIRECTORY:             dir.to_s,
        OOD_NSF_ACCESS_CURRENT_OUTAGES_URL: 'https://outages.example.org/current/',
        OOD_NSF_ACCESS_FUTURE_OUTAGES_URL:  'https://outages.example.org/future/'
      }) do
        File.open("#{dir}/layout.yml", 'w+') do |f|
          f.write({
            'dashboard_layout' => {
              'rows' => [
                { 'columns' => [{ 'width' => 12, 'widgets' => ['nsf_access_outages'] }] }
              ]
            }
          }.to_yaml)
        end

        sources = ConfigurationSingleton.new.connect_sources
        assert_includes sources, 'outages.example.org'
        refute_includes sources, 'operations-api.access-ci.org'
      end
    end
  end
  
  test "handles exception LoadError" do
    Dir.mktmpdir do |dir|
      with_modified_env({ OOD_CONFIG_D_DIRECTORY: dir.to_s }) do
        File.write("#{dir}/bad_erb.yml", '<%- require "wont_find_this_library" -%>')
        File.write("#{dir}/good.yml", 'csp_enabled: true')

        cfg = ConfigurationSingleton.new
        refute(cfg.nil?)
        assert(cfg.csp_enabled)
        assert(cfg.csp_enabled?)
      end
    end
  end

  test "boolean_configs, string_configs, and int_configs keys are alphabetically ordered" do
    c = ConfigurationSingleton.new
    [
      [:boolean_configs, c.boolean_configs],
      [:string_configs, c.string_configs],
      [:int_configs, c.int_configs]
    ].each do |name, configs|
      keys = configs.keys
      assert_equal keys.sort, keys,
                   "#{name} keys must be alphabetically ordered.\n" \
                   "Expected: #{keys.sort.inspect}\n" \
                   "Actual:   #{keys.inspect}"
    end
  end
end
