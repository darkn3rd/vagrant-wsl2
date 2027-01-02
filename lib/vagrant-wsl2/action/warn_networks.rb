# frozen_string_literal: true

require_relative "../network"

module VagrantPlugins
  module Wsl2
    module Action
      # Says which config.vm.network settings have no effect.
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

            if type == :private_network
              [:address_ignored, { ip: options[:ip] }] if options[:ip] && !Network.subnet(options)
            elsif type != :forwarded_port
              [:network_ignored, { type: type }]
            elsif options[:protocol].to_s == "udp"
              [:udp_ignored, { guest: options[:guest] }]
            end
          end
        end
      end
    end
  end
end
