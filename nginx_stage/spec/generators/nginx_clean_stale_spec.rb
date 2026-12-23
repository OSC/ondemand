# frozen_string_literal: true

require 'spec_helper'
require 'nginx_stage'
require 'tmpdir'
require 'socket'

describe 'nginx_clean stale state' do
  let(:dir) { Dir.mktmpdir }
  let(:run_dir) { File.join(dir, 'run') }
  let(:pid_path) { File.join(run_dir, 'passenger.pid') }
  let(:socket_path) { File.join(run_dir, 'passenger.sock') }
  let(:config_path) { File.join(dir, 'spec.conf') }
  let(:secret_path) { File.join(dir, 'spec.secret') }
  let(:generator) { NginxStage::NginxCleanGenerator.new(force: true) }

  before do
    FileUtils.mkdir_p(run_dir)
    File.write(pid_path, '4242')
    File.write(config_path, '')
    File.write(secret_path, '')
    allow(NginxStage).to receive(:pun_pid_path).and_return(pid_path)
    allow(NginxStage).to receive(:pun_socket_path).and_return(socket_path)
    allow(NginxStage).to receive(:pun_config_path).and_return(config_path)
    allow(NginxStage).to receive(:pun_secret_key_base_path).and_return(secret_path)
    allow(NginxStage).to receive(:active_users).and_return(['spec'])
    allow(NginxStage).to receive(:inactive_users).and_return([])
    allow(Process).to receive(:getpgid).with(4242).and_raise(Errno::ESRCH)
    allow(generator).to receive(:session_count).and_return(0)
  end

  after { FileUtils.remove_entry(dir) }

  it 'removes a stale disabled-user PID and empty run directory without signaling' do
    allow(NginxStage).to receive(:active_users).and_return([])
    allow(NginxStage).to receive(:inactive_users).and_return(['gone'])
    expect(Process).not_to receive(:kill)
    expect(generator).not_to receive('`')

    expect { generator.invoke }.to output("gone (disabled)\n").to_stdout.and output('').to_stderr
    [run_dir, config_path, secret_path].each { |path| expect(File).not_to exist(path) }
  end

  it 'preserves disabled-user state when the socket path is a dangling link' do
    allow(NginxStage).to receive(:active_users).and_return([])
    allow(NginxStage).to receive(:inactive_users).and_return(['gone'])
    expect(Process).not_to receive(:kill)
    expect(generator).not_to receive('`')
    File.symlink('missing', socket_path)

    expect { generator.invoke }.to output(/refusing to remove/).to_stderr
      .and output("gone (disabled)\n").to_stdout
    expect(File.symlink?(socket_path)).to be(true)
    [pid_path, config_path, secret_path].each { |path| expect(File).to exist(path) }
  end

  def stub_live_pid(title: "nginx: master process (spec) -c #{config_path}", executable_matches: true)
    allow(Process).to receive(:getpgid).with(4242).and_return(4242)
    allow(File).to receive(:binread).and_call_original
    allow(File).to receive(:binread).with('/proc/4242/cmdline').and_return("#{title}\0")
    allow(File).to receive(:binread).with('/proc/4242/stat').and_return("4242 (nginx) S #{'0 ' * 18}123")
    allow(File).to receive(:identical?).with('/proc/4242/exe', NginxStage.nginx_bin).and_return(executable_matches)
  end

  it 'preserves disabled-user state when the executable does not match' do
    allow(NginxStage).to receive(:active_users).and_return([])
    allow(NginxStage).to receive(:inactive_users).and_return(['gone'])
    stub_live_pid(executable_matches: false)
    expect(Process).not_to receive(:kill)

    expect { generator.invoke }.to output(/refusing to signal unverified PUN process 4242/).to_stderr
      .and output("gone (disabled)\n").to_stdout
    expect([pid_path, config_path, secret_path].all? { |path| File.exist?(path) }).to be(true)
  end
end
