# frozen_string_literal: true

require 'spec_helper_e2e'

describe 'Nginx stage' do
  def browser
    @browser ||= new_browser
  end

  after do
    if @browser
      begin
        @browser.close
      ensure
        clean_nginx
      end
    end
  end

  context 'missing users' do
    before(:all) do
      on hosts, 'mkdir /var/run/ondemand-nginx/deleted_user'
      on hosts, 'chmod 600 /var/run/ondemand-nginx/deleted_user'
      on hosts, 'echo -n 11111111 > /var/run/ondemand-nginx/deleted_user/passenger.pid'
      on hosts, 'echo -n 11111111 > /var/lib/ondemand-nginx/config/puns/deleted_user.conf'
      on hosts, 'echo -n 11111111 > /var/lib/ondemand-nginx/config/puns/deleted_user.secret_key_base.txt'
    end

    after(:all) do
      on hosts, 'rm -rf /var/run/ondemand-nginx/deleted_user'
      on hosts, 'rm -f /var/lib/ondemand-nginx/config/puns/deleted_user.conf /var/lib/ondemand-nginx/config/puns/deleted_user.secret_key_base.txt'
    end

    it 'removes stale files for a disabled user' do
      # get the 'ood' users' pun ready
      browser_login(browser)
      expect(browser.title).to eq('Dashboard - Open OnDemand')

      # Note there's no error here about 'deleted_user'
      on hosts, '/opt/ood/nginx_stage/sbin/nginx_stage nginx_clean --force' do |result|
        assert_equal result.stdout, "ood\ndeleted_user (disabled)\n"
      end
      # check on the target host, not the machine running rspec
      paths = ['/var/run/ondemand-nginx/deleted_user',
               '/var/lib/ondemand-nginx/config/puns/deleted_user.conf',
               '/var/lib/ondemand-nginx/config/puns/deleted_user.secret_key_base.txt']
      paths.each { |path| on hosts, "test ! -e #{path} && test ! -L #{path}" }
    end
  end
end
