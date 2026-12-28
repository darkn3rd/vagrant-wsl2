# frozen_string_literal: true

module VagrantPlugins
  module Wsl2
    module Action
      # `vagrant ssh -c`.
      class ShellRun
        def initialize(app, _env)
          @app = app
        end

        def call(env)
          machine = env[:machine]
          machine.provider.driver.wait_until_found
          args = machine.provider.driver.command_args(
            env[:ssh_run_command],
            user:  machine.provider.username,
            shell: machine.config.ssh.shell
          )
          system(Wsl::ENVIRONMENT, Wsl.path, *args)
          env[:ssh_run_exit_status] = $?.exitstatus || 255
          @app.call(env)
        end
      end
    end
  end
end
