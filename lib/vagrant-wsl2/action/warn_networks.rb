# frozen_string_literal: true

module VagrantPlugins
  module Wsl2
    module Action
      # Says which config.vm.network settings have no effect. WSL gives every
      # distro the same network and offers its ports on the Windows localhost
      # under the same numbers.
      class WarnNetworks
        def initialize(app, _env)
          @app = app
        end

        def call(env)
          self.class.warnings(env[:machine].config.vm.networks).each do |key, values|
            env[:ui].warn(I18n.t("vagrant_wsl2.#{key}", **values))
          end
          @app.call(env)
        end

        def self.warnings(networks)
          networks.filter_map do |type, options|
            next if options[:disabled] || options[:id].to_s == "ssh"

            if type != :forwarded_port
              [:network_ignored, { type: type }]
            elsif options[:guest].to_i != options[:host].to_i
              [:port_not_remapped, { guest: options[:guest], host: options[:host] }]
            end
          end
        end
      end
    end
  end
end
