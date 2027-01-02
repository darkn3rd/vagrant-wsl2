# frozen_string_literal: true

module VagrantPlugins
  module Wsl2
    module Action
      class Start
        def initialize(app, _env)
          @app = app
        end

        def call(env)
          machine = env[:machine]
          driver = machine.provider.driver
          env[:ui].info(I18n.t("vagrant_wsl2.starting", name: driver.name))
          driver.configure(self.class.settings(machine))
          networks = machine.config.vm.networks
          env[:wsl2_network_blocked] =
            driver.configure_network(private: Network.own?(networks), addresses: Network.addresses(networks))
          driver.keep_running
          @app.call(env)
        end

        # What to set in the guest's wsl.conf. WSL sets the hostname from it
        # at each start, so changing it in the guest any other way won't last.
        def self.settings(machine)
          config = machine.provider_config
          own = Hash.new { |hash, section| hash[section] = {} }
          own["user"]["default"] = machine.provider.username
          own["network"]["hostname"] = machine.config.vm.hostname if machine.config.vm.hostname
          own["boot"]["systemd"] = config.systemd unless config.systemd.nil?

          extra = config.conf.to_h { |section, values| [section.to_s, values.transform_keys(&:to_s)] }
          own.merge(extra) { |_, ours, theirs| ours.merge(theirs) }
        end
      end
    end
  end
end
