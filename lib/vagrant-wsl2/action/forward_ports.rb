# frozen_string_literal: true

require "socket"
require "vagrant/util/is_port_open"

module VagrantPlugins
  module Wsl2
    module Action
      # Offers ports of the guest on the Windows localhost under the numbers
      # in the Vagrantfile.
      class ForwardPorts
        Port = Struct.new(:guest, :host, :guest_ip, :auto_correct, keyword_init: true) do
          def target = "#{guest_ip}:#{guest}"
        end

        def self.ports(networks)
          networks.filter_map do |type, options|
            next if type != :forwarded_port || options[:disabled] || options[:id].to_s == "ssh"
            next if options[:protocol].to_s == "udp"

            Port.new(guest: options[:guest].to_i, host: options[:host].to_i,
                     guest_ip: options[:guest_ip] || "127.0.0.1", auto_correct: options[:auto_correct])
          end
        end

        # WSL offers every port under its own number already, so a machine only
        # needs its own network when a number changes.
        def self.needed?(networks)
          ports(networks).any? { |port| port.guest != port.host }
        end

        def initialize(app, _env, in_use: method(:in_use?), delay: 0.25)
          @app    = app
          @in_use = in_use
          @delay  = delay
        end

        # Looks for taken ports before the distro starts and forwards after.
        def call(env)
          machine = env[:machine]
          networks = machine.config.vm.networks
          return @app.call(env) unless self.class.needed?(networks)

          driver = machine.provider.driver
          ports = self.class.ports(networks)
          done = driver.state == :running ? driver.forwarded : []
          hosts = free_hosts(env, ports.reject { |port| done.include?(port.host) })
          @app.call(env)
          forward(env, driver, ports, hosts)
        end

        private

        def forward(env, driver, ports, hosts)
          unless driver.private?
            reason = env[:wsl2_network_blocked]
            env[:ui].warn(reason ? I18n.t("vagrant_wsl2.ports_blocked", reason: reason) : I18n.t("vagrant_wsl2.ports_need_reload"))
            return
          end

          done = driver.forwarded
          ports.each do |port|
            next if done.include?(port.host)

            host = hosts.fetch(port.host, port.host)
            driver.forward(port.host, host, port.target)
            env[:ui].detail(I18n.t("vagrant_wsl2.port_forwarded", host: host, guest: port.guest))
            env[:ui].warn(I18n.t("vagrant_wsl2.port_unreachable", host: host)) unless wait(40) { @in_use.call(host) }
          end
        end

        # The port to use for each one asked for.
        def free_hosts(env, ports)
          chosen = {}
          ports.each do |port|
            # A port of a machine that just stopped takes a moment to close.
            if wait(12) { !@in_use.call(port.host) }
              chosen[port.host] = port.host
              next
            end
            raise Errors::PortInUse, host: port.host, guest: port.guest unless port.auto_correct

            taken = ports.map(&:host) + chosen.values
            range = env[:machine].config.vm.usable_port_range
            free = range.find { |number| !taken.include?(number) && !@in_use.call(number) }
            raise Errors::PortInUse, host: port.host, guest: port.guest unless free

            env[:ui].info(I18n.t("vagrant_wsl2.port_corrected", host: port.host, guest: port.guest, free: free))
            chosen[port.host] = free
          end
          chosen
        end

        def wait(tries)
          tries.times do
            return true if yield

            sleep @delay
          end
          false
        end

        # Connecting finds a program that listens on all addresses, which
        # Windows lets another one share. Listening finds reserved ports.
        def in_use?(port)
          return true if Vagrant::Util::IsPortOpen.is_port_open?("127.0.0.1", port)

          TCPServer.new("127.0.0.1", port).close
          false
        rescue Errno::EADDRINUSE, Errno::EACCES
          true
        end
      end
    end
  end
end
