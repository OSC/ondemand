# frozen_string_literal: true

Rails.application.config.after_initialize do
  # With https://github.com/OSC/ondemand/pull/5699 Project Manager uses
  # auto_num_nodes instead of bc_num_nodes. Migrate existing launchers so they
  # continue to work and pick up dynamic min/max from other auto_ fields.
  # See https://github.com/OSC/ondemand/issues/6225
  Project.all.each do |project|
    project.launchers.each do |launcher|
      next unless launcher.editable?

      launcher.migrate_bc_num_nodes_to_auto_num_nodes!
    rescue StandardError => e
      Rails.logger.warn("Failed to migrate launcher #{launcher.id} to auto_num_nodes: #{e.class}: #{e.message}")
    end
  end
end
