# frozen_string_literal: true

Rails.application.config.after_initialize do
  # With https://github.com/OSC/ondemand/pull/5699 Project Manager uses
  # auto_num_nodes instead of bc_num_nodes. Migrate existing launchers so they
  # continue to work and pick up dynamic min/max from other auto_ fields.
  # See https://github.com/OSC/ondemand/issues/6225
  Project.all.each do |project|
    next if project.directory.blank?

    Dir.glob("#{Launcher.launchers_dir(project.directory)}/*/form.yml").each do |form_file|
      next unless File.writable?(form_file)

      contents = File.read(form_file)
      next unless contents.include?('bc_num_nodes')

      File.write(form_file, contents.gsub(/\bbc_num_nodes\b/, 'auto_num_nodes'))

      Dir.glob("#{File.dirname(form_file)}/*-cache.json").each do |cache_file|
        next unless File.writable?(cache_file)

        cache = File.read(cache_file)
        next unless cache.include?('bc_num_nodes')

        File.write(cache_file, cache.gsub(/\bbc_num_nodes\b/, 'auto_num_nodes'))
      end
    end
  end
end
