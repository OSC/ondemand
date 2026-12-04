# frozen_string_literal: true

require 'test_helper'

class PosixCopyDestinationTest < ActiveSupport::TestCase
  test 'copy rejects destinations inside the source, including symlinked ancestors' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      src = root.join('src')
      nested = src.join('nested').tap(&:mkpath)
      link = root.join('link').tap { |path| path.make_symlink(nested) }

      [src, nested, link].each do |parent|
        missing_parent = parent.join('missing')
        dest = missing_parent.join('copy')
        transfer = PosixTransfer.build(action: 'cp', files: { src.to_s => dest.to_s })
        transfer.perform

        refute transfer.success?
        assert_match(/cannot copy a directory into itself/, transfer.errors.full_messages.first)
        refute_predicate missing_parent, :exist?
      end
    end
  end
end
