# frozen_string_literal: true

# Be sure to restart your server when you modify this file.

if Rails.application.config.session_store.nil?
  begin
    user = Etc.getpwuid
    dir = Pathname.new("/var/tmp/#{user.name}")
    Dir.mkdir(dir.to_s, 0o0700) unless Dir.exist?(dir.to_s)

    stat = dir.stat
    correctly_owned = stat.uid == user.uid && stat.gid == user.gid && stat.mode == 0o040700 && dir.realpath.to_s == dir.to_s

    unless correctly_owned
      message = "#{dir} does not have correct ownership #{user.uid}:#{user.gid} #{stat.mode}"
      raise(StandardError, message)
    end

    Rails.application.config.session_store(:cache_store, cache: ActiveSupport::Cache::FileStore.new(dir))
  rescue StandardError => e
    warn "Cannot use cache store because of error: #{e.message}"
    kwargs = { key: '_dashboard_session', secure: Rails.env.production?, same_site: :strict }
    Rails.application.config.session_store(:cookie_store, **kwargs)
  end
end
