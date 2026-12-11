# frozen_string_literal: true

require 'spec_helper'
require 'nginx_stage'
require 'tmpdir'

RSpec.describe NginxStage, '.with_pun_start_lock' do
  it 'holds the lock during the block and releases it after an exception' do
    Dir.mktmpdir do |dir|
      config = File.join(dir, 'user.conf')
      allow(NginxStage).to receive(:pun_config_path).with(user: 'user').and_return(config)
      File.open("#{config}.lock", File::RDWR | File::CREAT, 0o644) do |other|
        expect do
          NginxStage.with_pun_start_lock(user: 'user') do
            expect(other.flock(File::LOCK_EX | File::LOCK_NB)).to be(false)
            raise 'failure'
          end
        end.to raise_error('failure')
        expect(other.flock(File::LOCK_EX | File::LOCK_NB)).to be(0)
      end
    end
  end
end
