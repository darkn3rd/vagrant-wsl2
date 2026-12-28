# frozen_string_literal: true

require "vagrant/util/safe_exec"

module VagrantPlugins
  module Wsl2
    module Action
      # `vagrant ssh`. Like Vagrant's SSHExec, replaces this process.
      class Shell
        def initialize(app, _env)
          @app = app
        end

        def call(env)
          extra = Array((env[:ssh_opts] || {})[:extra_args])
          env[:ui].warn(I18n.t("vagrant_wsl2.ssh_args_ignored", args: extra.join(" "))) if extra.any?

          provider = env[:machine].provider
          provider.driver.wait_until_found
          Vagrant::Util::SafeExec.exec(Wsl.path, *provider.driver.shell_args(provider.username))
        end
      end
    end
  end
end
