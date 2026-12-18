# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

class TransferTest < ActiveSupport::TestCase
  test 'copy command' do
    transfer = PosixTransfer.build action: 'cp', files: {
      '/Users/efranz/dev/ondemand/apps/dashboard/app'          => '/var/folders/w7/fn8w83s10510pkc5j2wq8cpnhxtn3j/T/d20210201-68201-u3azoj/app',
      '/Users/efranz/dev/ondemand/apps/dashboard/config'       => '/var/folders/w7/fn8w83s10510pkc5j2wq8cpnhxtn3j/T/d20210201-68201-u3azoj/config',
      '/Users/efranz/dev/ondemand/apps/dashboard/manifest.yml' => '/var/folders/w7/fn8w83s10510pkc5j2wq8cpnhxtn3j/T/d20210201-68201-u3azoj/manifest.yml'
    }

    expected = []
    assert_equal expected, transfer.commands
  end

  test 'percent progress' do
    transfer = Transfer.new
    transfer.stubs(:steps).returns(100)

    assert_equal 0, transfer.percent
    transfer.update_percent 1
    assert_equal 1, transfer.percent
    transfer.update_percent 50
    assert_equal 50, transfer.percent
    transfer.update_percent 100
    assert_equal 100, transfer.percent
  end

  test '1 step for file copy' do
    assert_equal 1, PosixTransfer.build(action: 'cp', files: { 'config.ru' => '/tmp/config.ru' }).steps
  end

  test '1 step for file removal' do
    assert_equal 1, PosixTransfer.build(action: 'rm', files: ['config.ru']).steps
  end

  test '1 step for file mv' do
    assert_equal 1, PosixTransfer.build(action: 'mv', files: { 'config.ru' => 'config.ru.2' }).steps
  end

  test 'move scheduling uses each source entry and exact destination parent' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      mount = root.join('mount').tap(&:mkdir)
      source = root.join('source').tap { |path| path.write('a') }
      same_mount_source = mount.join('other').tap { |path| path.write('b') }
      destination = mount.join('target')
      local_destination = root.join('target')
      local_stat = File.lstat(source)
      mounted_stat = Struct.new(:dev).new(local_stat.dev + 1)
      lstat = File.method(:lstat)
      stat = File.method(:stat)
      source_stat = ->(path) { path == same_mount_source.to_s ? mounted_stat : lstat.call(path) }
      parent_stat = ->(path) { path == mount.to_s ? mounted_stat : stat.call(path) }

      File.stub(:lstat, source_stat) do
        File.stub(:stat, parent_stat) do
          cross_device = PosixTransfer.build(action: 'mv', files: { source.to_s => destination.to_s })
          same_device = PosixTransfer.build(action: 'mv', files: { same_mount_source.to_s => destination.to_s })
          mixed = PosixTransfer.build(action: 'mv', files: {
            source.to_s => local_destination.to_s, same_mount_source.to_s => root.join('other').to_s
          })

          refute cross_device.synchronous?
          assert same_device.synchronous?
          refute mixed.synchronous?
          assert_equal 2, mixed.steps
        end
      end
    end
  end

  test 'copying a files is 1:1 files:steps' do
    files = Dir['bin/*'].map { |f| File.basename(f) }
    new_files = files.map { |f| "#{f}.2" }
    all_files = files.zip(new_files).to_h

    assert_equal(files.size, PosixTransfer.build(action: 'cp', files: all_files).steps)
  end

  # This tests https://github.com/OSC/ondemand/issues/1337 and fails if it's not patched
  test 'rm works when allowlists are enabled' do
    Dir.mktmpdir do |tmpdir|
      Configuration.stubs(:allowlist_paths).returns([tmpdir])

      f = "#{tmpdir}/myfile"
      FileUtils.touch f
      assert_equal true, File.exist?(f)

      t = PosixTransfer.build(action: 'rm', files: [f])
      assert_equal true, t.valid?, t.errors.full_messages.join('. ')
      assert_equal 1, t.steps

      t.perform
      assert_equal false, File.exist?(f)
    end
  end
end
