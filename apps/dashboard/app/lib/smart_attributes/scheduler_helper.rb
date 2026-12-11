# frozen_string_literal: true

module SmartAttributes
  # Shared logic for smart attributes whose strings depend on the scheduler,
  # such as the corresponding auto_* and bc_* attributes.
  module SchedulerHelper
    # The term the given scheduler uses for a queue.
    # @param fmt [String, nil] the scheduler (adapter) format
    # @return [String] 'Partition' for Slurm, 'Queue' otherwise
    def queue_label(fmt)
      case fmt.to_s
      when 'slurm'
        'Partition'
      else
        'Queue'
      end
    end
  end
end
