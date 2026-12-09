# frozen_string_literal: true

require 'test_helper'

module SmartAttributes
  class SchedulerHelperTest < ActiveSupport::TestCase
    include SmartAttributes::SchedulerHelper

    test 'queue_label is Partition for slurm' do
      assert_equal('Partition', queue_label('slurm'))
      assert_equal('Partition', queue_label(:slurm))
    end

    test 'queue_label is Queue for other schedulers' do
      ['torque', 'pbspro', 'lsf', 'sge', nil].each do |fmt|
        assert_equal('Queue', queue_label(fmt))
      end
    end

    test 'bc_queue label toggles on scheduler' do
      attribute = SmartAttributes::AttributeFactory.build_bc_queue({})
      assert_equal('Queue', attribute.label)
      assert_equal('Queue', attribute.label(fmt: 'pbspro'))
      assert_equal('Partition', attribute.label(fmt: 'slurm'))
    end

    test 'bc_queue label can be overridden' do
      attribute = SmartAttributes::AttributeFactory.build_bc_queue({ label: 'My Queue' })
      assert_equal('My Queue', attribute.label(fmt: 'slurm'))
    end

    test 'auto_queues label toggles on scheduler' do
      attribute = SmartAttributes::Attributes::AutoQueues.new('auto_queues', {})
      assert_equal('Queue', attribute.label)
      assert_equal('Queue', attribute.label(fmt: 'pbspro'))
      assert_equal('Partition', attribute.label(fmt: 'slurm'))
    end

    test 'auto_queues label can be overridden' do
      attribute = SmartAttributes::Attributes::AutoQueues.new('auto_queues', { label: 'My Queue' })
      assert_equal('My Queue', attribute.label(fmt: 'slurm'))
    end
  end
end
