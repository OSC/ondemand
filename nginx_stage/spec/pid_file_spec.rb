# frozen_string_literal: true

require 'spec_helper'
require 'nginx_stage'
require 'tmpdir'
require 'fileutils'

describe NginxStage::PidFile do
  let(:dir) { Dir.mktmpdir }
  let(:path) { File.join(dir, 'passenger.pid') }

  after { FileUtils.remove_entry(dir) }

  it 'accepts a positive decimal PID with whitespace and leading zeroes' do
    File.write(path, " 0123\n")

    expect(described_class.new(path).pid).to eq(123)
  end

  it 'accepts the maximum signed Linux pid_t value' do
    File.write(path, (2**31 - 1).to_s)

    expect(described_class.new(path).pid).to eq(2**31 - 1)
  end

  [
    '', "\n", '0', '-1', '+1', '12abc', '1 2', '2147483648',
    '99999999999', '00000000000', '1_23', 'garbage', "\x00123", "123\x00\n"
  ].each do |contents|
    it "rejects invalid PID contents #{contents.inspect}" do
      File.binwrite(path, contents)
      expect(Process).not_to receive(:getpgid)

      expect { described_class.new(path).running_process? }.to raise_error(NginxStage::InvalidPidFile)
    end
  end

  it 'accepts surrounding whitespace without an arbitrary file size limit' do
    File.write(path, '123' + ' ' * 30 + "\n")

    expect(described_class.new(path).pid).to eq(123)
  end

  it 'recognizes the current process from its positive PID' do
    File.write(path, "#{Process.pid}\n")

    expect(described_class.new(path).running_process?).to be(true)
  end

  it 'returns false when a valid PID no longer exists' do
    File.write(path, "123\n")
    allow(Process).to receive(:getpgid).with(123).and_raise(Errno::ESRCH)

    expect(described_class.new(path).running_process?).to be(false)
  end

  it 'rejects a non-regular PID path' do
    Dir.mkdir(path)

    expect { described_class.new(path) }.to raise_error(NginxStage::InvalidPidFile)
  end

  it 'preserves the missing-file error' do
    expect { described_class.new(path) }.to raise_error(NginxStage::MissingPidFile)
  end
end
