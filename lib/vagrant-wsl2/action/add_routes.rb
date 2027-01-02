# frozen_string_literal: true

require_relative "../network"
require_relative "../windows_route"

module VagrantPlugins
  module Wsl2
    module Action
      # Says whether Windows can reach the private_network addresses, and adds
      # the routes that are missing when wsl.route is set.
      class AddRoutes
        # Subnets that Windows can't reach, each with the wsl.route it was tried
        # with, so that the next machine of the same `vagrant up` doesn't ask or
        # explain it again. One that sets wsl.route still gets its try after one
        # that doesn't.
        @unreachable = []
        class << self
          attr_reader :unreachable
        end

        def initialize(app, _env, windows: WindowsRoute)
          @app     = app
          @windows = windows
        end

        # After the distro starts: Windows has no WSL adapter before.
        def call(env)
          @app.call(env)
          machine = env[:machine]
          addresses = Network.addresses(machine.config.vm.networks)
          driver = machine.provider.driver
          return if addresses.empty? || !driver.private?

          add = machine.provider_config.route
          present = driver.addresses
          addresses.each do |address|
            ip, subnet = address.split("=")
            # Added to the Vagrantfile while the machine was running.
            unless present.include?(ip)
              say(env[:ui], :warn, :address_needs_reload, ip: ip)
              next
            end
            next if [true, add].any? { |tried| self.class.unreachable.include?([subnet, tried]) }
            next if reachable?(env[:ui], ip, subnet, add: add)

            self.class.unreachable << [subnet, add]
          end
        end

        private

        def reachable?(ui, ip, subnet, add:)
          routes = @windows.list
          used = @windows.find(routes, ip)
          adapter = @windows.wsl_range(routes)
          if used && !used.wsl?
            say(ui, add ? :warn : :detail, :route_conflict, ip: ip, used: cidr(used), adapter: used.adapter)
            return false
          end

          unless used
            range = adapter ? cidr(adapter) : "unknown"
            unless add
              say(ui, :detail, :route_missing, ip: ip, range: range)
              return false
            end
            if adapter
              say(ui, :info, :route_adding, ip: ip, range: range, subnet: subnet)
              @windows.add(subnet, adapter.interface)
            end
            unless adapter && @windows.find(@windows.list, ip)&.wsl?
              say(ui, :warn, :route_not_added, ip: ip, subnet: subnet)
              return false
            end
          end
          say(ui, :detail, :route_ready, ip: ip)
          true
        end

        def say(ui, level, key, **values)
          ui.public_send(level, I18n.t("vagrant_wsl2.#{key}", **values))
        end

        def cidr(route) = "#{route.subnet}/#{route.subnet.prefix}"
      end
    end
  end
end
