module NginxStage
  # This generator cleans all running per-user NGINX processes that are
  # inactive (i.e., not active connections).
  class NginxCleanGenerator < Generator

    include NginxStage::SessionFinder

    # Forced cleanup skips the process listing regardless of active sessions.
    def session_count(user)
      return 0 if force

      super
    end

    desc 'Clean all user running PUNs with no active connections'

    footer <<-EOF.gsub(/^ {4}/, '')
    Examples:
        To clean up any running per-user nginx process with no active
        connections:

            nginx_stage nginx_clean

        this displays the users who had their PUNs shutdown.

        To clean up ALL running per-user nginx processes whether it has an
        active connection or not:

            nginx_stage nginx_clean --force

        this also displays the users who had their PUNs shutdown.

        To clean up ALL running per-user nginx processes belonging to a specific user
        whether it has an active connection or not:

            nginx_stage nginx_clean --force --user exampleuser

        this also displays the users who had their PUNs shutdown.

        To ONLY display the users with inactive PUNs:

            nginx_stage nginx_clean --skip-nginx

        this won't terminate their per-user nginx process.
    EOF

    # Whether we forcefully kill all PUNs even if they have connections
    add_option :force do
      {
        opt_args: ["-f", "--[no-]force", "# Force clean ALL per-user nginx processes", "# Default: false"],
        default: false
      }
    end

    add_option :user do
      {
        opt_args: ["-u", "--user=USER", "# Operate on specific user", "# Default: nil (all users)"],
        default: nil,
      }
    end

    # Accepts `skip_nginx` as an option
    add_skip_nginx_support

    # Find users with PUNs that have no active sessions and kill the process
    add_hook :delete_puns_of_users_with_no_sessions do
      NginxStage.active_users.each do |u|
        begin
          next if (user && user != u.to_s)
          pid_path = PidFile.new NginxStage.pun_pid_path(user: u)
          socket = SocketFile.new NginxStage.pun_socket_path(user: u)
          sessions = session_count(u)
          cleanup_stale_files(pid_path, socket) unless skip_nginx || pid_path.running_process?
          if sessions.zero? || force
            puts u
            if !skip_nginx
              NginxStage.clean_nginx_env(user: u)
              o, s = Open3.capture2e(
                NginxStage.nginx_bin,
                *NginxStage.nginx_args(user: u, signal: :stop)
              )
              $stderr.puts o unless s.success?
            end
          end
        rescue
          $stderr.puts "#{$!.to_s}"
        end
      end

      pid_parent_dirs_to_remove_later = []
      NginxStage.inactive_users.each do |u|
        next if user && user != u
        begin
          puts "#{u} (disabled)"
          next if skip_nginx
          NginxStage.with_pun_start_lock(user: u) do
            next if account_exists?(u)

            pid_path = PidFile.new NginxStage.pun_pid_path(user: u)
            running = pid_path.running_process?
            if running
              # A disabled account cannot be looked up while loading the nginx config.
              stop_pun(pid_path.pid, u)
            else
              # Leave possible listeners and unrecognized socket paths alone.
              require_absent_socket(NginxStage.pun_socket_path(user: u))
            end

            remove_path(NginxStage.pun_secret_key_base_path(user: u))
            remove_path(NginxStage.pun_config_path(user: u))
            # No master remains to unlink a stale PID during shutdown.
            File.delete(pid_path.to_s) unless running
            pid_parent_dirs_to_remove_later << Pathname.new(pid_path.to_s).parent
          end
        rescue StandardError => e
          warn "Error trying to clean up disabled user #{u}: #{e.message}"
        end
      end

      # Remove the PID path parent directories now that the nginx processes have
      # had time to clean up their Passenger PID file and socket.
      pid_parent_dirs_to_remove_later.each do |dir|
        begin
          begin
            FileUtils.rmdir(dir)
          rescue Errno::ENOTEMPTY
            # Wait for a short time, while Nginx cleans up its PID file.
            sleep(0.5)
            # Then try again once.
            FileUtils.rmdir(dir)
          end
        rescue StandardError => e
          warn "Error trying to clean up the PID file directory '#{dir}' of disabled user: #{e.message}"
        end
      end
    end

    def cleanup_stale_files(pid_path, socket)
      pid_path.delete
      socket.delete

      $stderr.puts "stale pid file removed: #{pid_path.to_s}"
    end

    private

    def account_exists?(user)
      NginxStage::User.new(user)
      true
    rescue ArgumentError
      false
    end

    def remove_path(path)
      File.delete(path)
    rescue Errno::ENOENT
      nil
    end

    def stop_pun(pid, user)
      unless pid.positive? && pun_master?(pid, NginxStage.pun_config_path(user: user))
        raise Error, "refusing to signal unverified PUN process #{pid} for #{user}"
      end

      # TERM is nginx -s stop. Signal the verified PID directly so nginx does
      # not reread the PID file or try to load a disabled user's config.
      Process.kill('TERM', pid)
    end

    def pun_master?(pid, config_path)
      start_time = process_start_time(pid)
      title = File.binread("/proc/#{pid}/cmdline").split("\0", 2).first.to_s
      start_time && title.start_with?('nginx: master process ') && title.end_with?(" -c #{config_path}") &&
        nginx_executable?(pid) && start_time == process_start_time(pid)
    rescue SystemCallError
      false
    end

    def nginx_executable?(pid)
      executable = "/proc/#{pid}/exe"
      installed = NginxStage.nginx_bin
      File.identical?(executable, installed) ||
        File.readlink(executable) == "#{File.realpath(installed)} (deleted)"
    end

    def process_start_time(pid)
      # Fields after the final ') ' start with field 3; starttime is field 22.
      File.binread("/proc/#{pid}/stat").rpartition(') ').last.split[19]
    end

    def require_absent_socket(path)
      File.lstat(path)
      raise Error, "refusing to remove PUN state while socket path exists: #{path}"
    rescue Errno::ENOENT
      nil
    end
  end
end
