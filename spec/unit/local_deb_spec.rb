# frozen_string_literal: true

require 'tmpdir'
require 'fileutils'
require_relative '../e2e/e2e_helper'

RSpec.describe 'local Debian package selection' do
  it 'requires exactly one locally built ondemand package' do
    Dir.mktmpdir do |dir|
      helper = Object.new
      allow(helper).to receive(:proj_root).and_return(dir)
      allow(helper).to receive(:dist).and_return('debian-12')
      allow(helper).to receive(:arch).and_return('aarch64')
      package_dir = File.join(dir, 'dist/debian-12-aarch64')
      FileUtils.mkdir_p(package_dir)
      expect { helper.send(:built_ondemand_deb) }.to raise_error(/found 0/)
      package = File.join(package_dir, 'ondemand_4.2_arm64.deb')
      File.write(package, '')
      File.write(File.join(package_dir, 'ondemand-dex_4.2_arm64.deb'), '')
      expect(helper.send(:built_ondemand_deb)).to eq(package)
      File.write(File.join(package_dir, 'ondemand_4.1_arm64.deb'), '')
      expect { helper.send(:built_ondemand_deb) }.to raise_error(/found 2/)
    end
  end
  it 'verifies the transferred checksum and installs the local file explicitly' do
    Dir.mktmpdir do |dir|
      package = File.join(dir, 'ondemand_4.2_arm64.deb')
      File.write(package, 'artifact')
      helper = Object.new
      allow(helper).to receive(:built_ondemand_deb).and_return(package)
      allow(helper).to receive(:hosts).and_return(:target)
      allow(helper).to receive(:packager).and_return('apt')
      expect(helper).to receive(:on).with(:target, /sha256sum .*#{Digest::SHA256.file(package).hexdigest}/).ordered
      expect(helper).to receive(:on).with(:target, 'apt install -y --reinstall /repo/ondemand_4.2_arm64.deb ondemand-dex').ordered
      expect(helper).to receive(:on).with(:target, /dpkg-query.*dpkg-deb/).ordered
      helper.send(:install_local_ondemand_deb)
    end
  end
end
