# frozen_string_literal: true

require "log4r"
require "shellwords"

require_relative "errors"
require_relative "network"
require_relative "registry"
require_relative "wsl"
require_relative "wsl_conf"

module VagrantPlugins
  module Wsl2
    # One machine's distro. The machine id is the GUID WSL gives a distro
    # when it's registered, not its name: if the distro is unregistered by hand
    # and another gets the same name, Vagrant won't take it for this machine,
    # and `vagrant destroy` can't delete it.
    class Driver
      # Reads the command from stdin, where nothing between Vagrant and the
      # guest can change its quoting, then runs it with the shell in $2, or sh
      # when the guest doesn't have that. LANG comes from the Windows display
      # language, and the guest may not have that locale.
      RUN = <<~'SH'.lines.map(&:strip).join("; ").freeze
        s=$(head -c "$1"; echo x)
        cd "$HOME" 2>/dev/null || cd /
        export LANG=C.UTF-8
        shell=$2
        command -v "${shell%% *}" >/dev/null || shell="sh -l"
        exec $shell -c "${s%x}" </dev/null
      SH

      # The same for `vagrant ssh -c`, where stdin belongs to the user.
      RUN_ATTACHED = RUN.sub('head -c "$1"', 'printf %s "$1" | base64 -d')
                        .delete_suffix(" </dev/null").freeze

      # WSL stops a distro seconds after its last wsl.exe session ends, along
      # with its services. A process that a session leaves behind keeps it up.
      KEEPALIVE_PID = "/run/vagrant-wsl2.pid"
      KEEPALIVE = <<~SH
        command -v setsid >/dev/null || { echo "The image has no setsid command (util-linux or busybox)." >&2; exit 1; }
        rm -f #{KEEPALIVE_PID}
        setsid sh -c 'echo $$ > #{KEEPALIVE_PID}; while :; do sleep 86400; done' </dev/null >/dev/null 2>&1 &
        tries=0
        until [ -s #{KEEPALIVE_PID} ]; do
          tries=$((tries + 1))
          [ $tries -le 100 ] || { echo "The process that keeps the distro running did not start." >&2; exit 1; }
          sleep 0.1
        done
      SH
      KEPT = "[ -s #{KEEPALIVE_PID} ] && kill -0 \"$(cat #{KEEPALIVE_PID})\" 2>/dev/null"

      # Done when systemd has started everything, or straight away without it.
      BOOTED = <<~SH
        [ -d /run/systemd/system ] || exit 0
        case "$(systemctl is-system-running 2>/dev/null)" in
          running|degraded) exit 0 ;;
          *) exit 1 ;;
        esac
      SH

      # While a distro restarts and others are starting or stopping, WSL can
      # deny for a moment that it exists. The command hasn't run then, so it's
      # safe to try again.
      NOT_FOUND = "WSL_E_DISTRO_NOT_FOUND"
      NOT_FOUND_RETRIES = 10

      def initialize(id, wsl: Wsl, registry: Registry, retry_delay: 1)
        @id          = id
        @wsl         = wsl
        @registry    = registry
        @retry_delay = retry_delay
        @logger      = Log4r::Logger.new("vagrant::wsl2::driver")
      end

      # The distro's current name, or nil when it's not registered any more.
      def name
        @registry.name(@id)
      end

      def state
        current = name
        return :not_created unless current

        running?(current) ? :running : :stopped
      end

      def name_taken?(candidate)
        @registry.distros.any? { |distro| distro.name.casecmp?(candidate) }
      end

      # Whether wsl.exe is the one that is updated separately from Windows.
      # The older one built into Windows has no --version.
      def current_wsl?
        @wsl.run("--version").success?
      end

      # Registers image as a new distro and returns its id.
      def import(new_name, dir, image)
        @wsl.run!("--import", new_name, windows_path(dir), windows_path(image), "--version", "2")
        @id = @registry.distros.find { |distro| distro.name.casecmp?(new_name) }&.id
        @id || raise(Errors::ImportedIdNotFound, name: new_name)
      end

      # Runs a shell command in the guest. Starts the distro if it's stopped.
      # In the distro's own network if it has one, unless shared is true.
      def execute(command, user: "root", shell: "sh", shared: false, &block)
        command = command.encode(Encoding::UTF_8).b
        run = ["sh", "-c", RUN, "sh", command.bytesize.to_s, shell]
        session = shared ? ["-u", user, "--exec", *run] : session_args(user, run)
        result = until_found { |name| @wsl.run("-d", name, *session, stdin: command, &block) }
        return result if result.status

        raise Errors::WslFailed, command: "wsl.exe -d #{name} -u #{user}", output: result.output
      end

      def execute!(command, **options)
        result = execute(command, **options)
        return result if result.success?

        raise Errors::GuestSetupFailed, output: result.output
      end

      # For commands that go straight to the terminal, which execute can't
      # try again.
      def wait_until_found
        execute("true")
      end

      # wsl.exe arguments for an interactive shell.
      def shell_args(user)
        return ["-d", name!, "-u", user, "--cd", "~"] unless private?

        ["-d", name!, *session_args(user, ["sh", "-c", Network::LOGIN])]
      end

      # wsl.exe arguments that run a command on the caller's terminal.
      def command_args(command, user:, shell:)
        ["-d", name!, *session_args(user, ["sh", "-c", RUN_ATTACHED, "sh", [command].pack("m0"), shell])]
      end

      # Changes settings in the guest's /etc/wsl.conf, which WSL reads when
      # the distro starts, so a change stops the distro.
      def configure(settings)
        current = execute!("cat /etc/wsl.conf 2>/dev/null || true").stdout
        wanted = WslConf.merge(current, settings)
        return if wanted == current

        execute!("printf %s #{quote(wanted)} > /etc/wsl.conf")
        halt
      end

      # Whether the running distro has a network of its own.
      def private?
        @private = execute(Network::CHECK, shared: true).success? if @private.nil?
        @private
      end

      # The IPv4 addresses that the running distro has in its own network.
      def addresses
        execute!("ip -4 -o addr show dev eth0").stdout.scan(%r{ inet ([\d.]+)/}).flatten
      end

      # Gives the distro its own network or puts it back in the shared one,
      # which takes effect when it starts, so a change stops the distro.
      # Returns the reason when it can't have its own.
      def configure_network(private:, addresses: [])
        if private
          result = execute(Network.private(addresses), shared: true)
          blocked = result.stderr.strip if result.status == Network::UNSUPPORTED
          raise Errors::GuestSetupFailed, output: result.output unless blocked || result.success?
        end
        result = execute!(Network::SHARED, shared: true) if !private || blocked
        own = private && !blocked
        # When setting it up failed the last time, this start may do better.
        halt if result.stdout.include?("changed") || (own && !private?)
        return blocked if !own || private?

        taken = execute("cat #{Network::DIR}/taken 2>/dev/null", shared: true).stdout.strip
        return "setting it up failed, see #{Network::LOG} in the guest" if taken.empty?

        halt
        raise Errors::AddressInUse, ip: taken
      end

      # The ids of the ports that are forwarded.
      def forwarded
        execute(Network::FORWARDED, shared: true).stdout.scan(/^#{Network::UNIT}(\d+)\.socket/).flatten.map(&:to_i)
      end

      def forward(id, host, target)
        execute!(Network.forward(id, host, target), shared: true)
      end

      # Creates user with passwordless sudo, unless the image has it already.
      # The shell provisioner leaves its script behind, which another user
      # couldn't overwrite after `config.ssh.username` changes.
      def ensure_user(user)
        execute!(<<~SH)
          set -e
          user=#{quote(user)}
          if ! id -u "$user" >/dev/null 2>&1; then
            shell=$(command -v bash || echo /bin/sh)
            if command -v useradd >/dev/null; then
              useradd --create-home --shell "$shell" "$user"
            else
              adduser -D -s "$shell" "$user"
            fi
          fi
          if [ "$user" != root ] && [ ! -e "/etc/sudoers.d/$user" ]; then
            mkdir -p /etc/sudoers.d
            printf '%s ALL=(ALL) NOPASSWD: ALL\\n' "$user" > "/etc/sudoers.d/$user"
            chmod 0440 "/etc/sudoers.d/$user"
          fi
          if [ -e /tmp/vagrant-shell ]; then
            chown -h "$user" /tmp/vagrant-shell
          fi
        SH
      end

      def keep_running
        execute!("#{KEPT} || {\n#{KEEPALIVE}}")
      end

      # Whether `vagrant up` started the distro, as opposed to someone opening
      # a terminal in it.
      def kept_running?
        state == :running && execute(KEPT).success?
      end

      # Never starts a stopped distro.
      def booted?
        state == :running && execute(BOOTED).success?
      end

      def user_ids(user, group = nil)
        found = execute!("echo uid=$(#{user_id(user)}); echo gid=$(#{group_id(user, group)})").stdout
        uid = found[/^uid=(\d+)$/, 1] || raise(Errors::IdNotFound, kind: "user", name: user)
        gid = found[/^gid=(\d+)$/, 1] || raise(Errors::IdNotFound, kind: "group", name: group || user)
        { uid: uid, gid: gid }
      end

      def mount(host_path, guest_path, options)
        source = quote(windows_path(host_path))
        target = quote(guest_path)
        execute!("mkdir -p #{target} && { mountpoint -q #{target} || " \
                 "mount -t drvfs -o #{quote(options.join(","))} #{source} #{target}; }")
      end

      def unmount(guest_path)
        execute("umount #{quote(guest_path)}")
      end

      # systemd stops its services before the distro goes away.
      def halt
        manage("--terminate")
        @private = nil
      end

      def destroy
        manage("--unregister")
      end

      def windows_path(path)
        path.to_s.tr("/", "\\")
      end

      def quote(text)
        Shellwords.escape(text)
      end

      private

      # Yields the distro's name to a block that runs wsl.exe, again while WSL
      # denies that the distro exists. Returns the last result.
      def until_found
        result = nil
        (NOT_FOUND_RETRIES + 1).times do |attempt|
          sleep @retry_delay if attempt.positive?
          # name! raises if the distro really is gone.
          result = yield name!
          break if result.status || !result.output.include?(NOT_FOUND)

          @logger.info("WSL did not find #{name}, though it is registered; trying again")
        end
        result
      end

      # Runs a wsl.exe command that takes only the distro's name.
      def manage(option)
        result = until_found { |name| @wsl.run(option, name) }
        return result if result.success?

        raise Errors::WslFailed, command: "wsl.exe #{option} #{name}", output: result.output
      end

      # wsl.exe arguments that run a command as user.
      def session_args(user, command)
        return ["-u", user, "--exec", *command] unless private?

        ["-u", "root", "--exec", "sh", "-c", Network::ENTER, "sh", user, *command]
      end

      def name!
        raise Vagrant::Errors::VMNotCreatedError unless @id

        name || raise(Errors::WslFailed, command: "wsl.exe", output: "distro #{@id} is not registered")
      end

      def user_id(user)
        user.to_s.match?(/\A\d+\z/) ? "echo #{user}" : "id -u #{quote(user)} 2>/dev/null"
      end

      def group_id(user, group)
        return "id -g #{quote(user)} 2>/dev/null" unless group
        return "echo #{group}" if group.to_s.match?(/\A\d+\z/)

        "grep #{quote("^#{group}:")} /etc/group | cut -d: -f3"
      end

      # wsl.exe prints a message and fails when nothing is running.
      def running?(current)
        result = @wsl.run("--list", "--running", "--quiet")
        result.success? && result.stdout.lines.any? { |line| line.strip.casecmp?(current) }
      end
    end
  end
end
