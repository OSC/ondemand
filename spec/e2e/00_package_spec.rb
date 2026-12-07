# frozen_string_literal: true

require 'spec_helper_e2e'

describe 'OnDemand installed with packages' do
  describe package('ondemand') do
    it { is_expected.to be_installed }
  end

  describe file(host_portal_config) do
    it { is_expected.to exist }
    it { is_expected.to be_owned_by('root') }
    it { is_expected.to be_grouped_into(apache_user) }
    it { is_expected.to be_mode('640') }
  end

  describe file('/etc/apache2/sites-enabled/ood-portal.conf'), if: host_inventory['platform'] == 'ubuntu' do
    it { is_expected.to be_linked_to('../sites-available/ood-portal.conf') }
  end

  describe file('/opt/ood/ondemand/enable'), if: host_inventory['platform'] == 'ubuntu' do
    it { is_expected.to be_file }
    its(:content) { is_expected.to include "GEM_PATH=" }
    its(:content) { is_expected.to include "RUBYLIB=" }
  end

  describe file('/etc/sudoers.d/ood') do
    it { is_expected.to be_file }
    if host_inventory['platform'] == 'ubuntu' && host_inventory['platform_version'].to_i >= 26
      its(:content) { is_expected.to include "Defaults:#{apache_user} !pwfeedback, !use_pty" }
    else
      its(:content) { is_expected.to include "Defaults:#{apache_user} !requiretty, !authenticate" }
    end
  end

  describe file('/etc/cron.d/ood') do
    it { is_expected.to be_file }
  end

  describe file('/etc/logrotate.d/ood') do
    it { is_expected.to be_file }
    its(:content) { is_expected.to include '/var/log/ondemand-nginx/*/access.log /var/log/ondemand-nginx/*/error.log' }
  end

  describe file("/etc/systemd/system/#{apache_service}.service.d/ood.conf") do
    it { is_expected.to be_file }
    if host_inventory['platform'] == 'ubuntu' && host_inventory['platform_version'].to_i >= 26
      its(:content) { is_expected.to match %r{InaccessiblePaths=} }
      its(:content) { is_expected.not_to match %r{InaccessiblePaths=-?/etc/ssh} }
      its(:content) { is_expected.to match(/^MemoryDenyWriteExecute=no$/) }
    else
      its(:content) { is_expected.not_to match %r{InaccessiblePaths=} }
    end
  end

  # PUNs are started by Apache and inherit the sandbox of its unit.
  describe command("systemctl show --property=InaccessiblePaths,MemoryDenyWriteExecute #{apache_service}") do
    its(:stdout) { is_expected.not_to match %r{/etc/ssh} }
    if host_inventory['platform'] == 'ubuntu' && host_inventory['platform_version'].to_i >= 26
      its(:stdout) { is_expected.to include('MemoryDenyWriteExecute=no') }
    end
  end

  describe file("/etc/systemd/system/#{apache_service}.service.d/ood-portal.conf") do
    it { is_expected.to be_file }
    its(:content) { is_expected.to include "ExecReload=#{apache_reload}" }
  end

  describe file('/usr/lib/tmpfiles.d/ondemand-nginx.conf') do
    it { is_expected.to be_file }
    its(:content) { is_expected.to match %r{^d /run/ondemand-nginx} }
    its(:content) { is_expected.to match %r{^Z /run/ondemand-nginx} }
  end

  describe file('/var/www/ood/public/logo.png') do
    it { is_expected.to be_file }
  end

  describe file('/var/www/ood/public/favicon.ico') do
    it { is_expected.to be_file }
  end

  describe user('ondemand-nginx') do
    it { is_expected.to exist }
    it { is_expected.to belong_to_primary_group('ondemand-nginx') }
    it { is_expected.to have_home_directory('/var/lib/ondemand-nginx') }
    it { is_expected.to have_login_shell('/sbin/nologin') }
  end

  describe group('ondemand-nginx') do
    it { is_expected.to exist }
  end

  describe file('/var/lib/ondemand-nginx') do
    it { is_expected.to be_directory }
    it { is_expected.to be_mode(700) }
    it { is_expected.to be_owned_by('ondemand-nginx') }
    it { is_expected.to be_grouped_into('ondemand-nginx') }
  end

  describe file('/var/lib/ondemand-nginx/tmp') do
    it { is_expected.to be_directory }
    it { is_expected.to be_mode(700) }
    it { is_expected.to be_owned_by('ondemand-nginx') }
    it { is_expected.to be_grouped_into('ondemand-nginx') }
  end

  describe file('/var/log/ondemand-nginx') do
    it { is_expected.to be_directory }
    it { is_expected.to be_mode(700) }
    it { is_expected.to be_owned_by('ondemand-nginx') }
    it { is_expected.to be_grouped_into('ondemand-nginx') }
  end

  describe file('/var/www/ood/apps/sys/projects') do
    it { is_expected.to be_directory }
    it { is_expected.to be_mode(755) }
    it { is_expected.to be_owned_by('root') }
    it { is_expected.to be_grouped_into('root') }
  end

  describe file('/var/www/ood/apps/sys/projects/manifest.yml') do
    it { is_expected.to be_file }
    it { is_expected.to be_mode(644) }
    it { is_expected.to be_owned_by('root') }
    it { is_expected.to be_grouped_into('root') }
  end

  describe file('/etc/ood/config/ondemand.d') do
    it { is_expected.to be_directory }
    it { is_expected.to be_mode(755) }
    it { is_expected.to be_owned_by('root') }
    it { is_expected.to be_grouped_into('root') }
  end

  describe command("find #{ood_gems_path} -perm /002 ! -type l -exec ls -la {} \\;") do
    its(:stdout) { is_expected.to be_empty }
  end
end
