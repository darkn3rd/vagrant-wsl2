# frozen_string_literal: true

require "ipaddr"

require_relative "wsl"

module VagrantPlugins
  module Wsl2
    # Reads the routes of Windows, and adds one to the WSL adapter.
    module WindowsRoute
      # Name of the adapter that WSL creates when it starts. Some versions
      # have more after WSL.
      ADAPTER = /\AvEthernet \(WSL/

      Route = Struct.new(:interface, :subnet, :protocol, :adapter) do
        def wsl? = adapter.match?(ADAPTER)
      end

      LIST = 'Get-NetRoute -AddressFamily IPv4 -ErrorAction Stop | ' \
             'ForEach-Object { "$($_.ifIndex) $($_.DestinationPrefix) $($_.Protocol) $($_.InterfaceAlias)" }'

      module_function

      def list
        parse(powershell(LIST).stdout)
      end

      def parse(text)
        text.lines.filter_map do |line|
          interface, subnet, protocol, adapter = line.strip.split(" ", 4)
          Route.new(interface.to_i, IPAddr.new(subnet), protocol, adapter) if adapter
        end
      end

      # The route that Windows uses for ip, or nil when that is the way to the
      # internet. Some VPNs replace the default route with two /1 ones.
      def find(routes, ip)
        routes.select { |route| route.subnet.prefix > 1 && route.subnet.include?(ip) }
              .max_by { |route| route.subnet.prefix }
      end

      # The range that WSL gives its distros addresses from. Windows makes the
      # Local routes of an adapter itself, others were added.
      def wsl_range(routes)
        routes.find do |route|
          route.wsl? && route.protocol == "Local" && (2..31).cover?(route.subnet.prefix) &&
            !IPAddr.new("224.0.0.0/4").include?(route.subnet)
        end
      end

      # Windows asks for permission, and the route is gone when it restarts.
      def add(subnet, interface)
        script = "New-NetRoute -DestinationPrefix '#{subnet}' -InterfaceIndex #{Integer(interface)} " \
                 "-PolicyStore ActiveStore -ErrorAction Stop"
        powershell(<<~PS)
          Start-Process "$PSHOME\\powershell.exe" -Verb RunAs -WindowStyle Hidden -Wait -ErrorAction Stop `
            -ArgumentList '-NoProfile -NonInteractive -EncodedCommand #{encode(script)}'
        PS
      end

      def powershell(script)
        path = File.join(ENV.fetch("SystemRoot", "C:/Windows").tr("\\", "/"),
                         "System32/WindowsPowerShell/v1.0/powershell.exe")
        Wsl.capture([{}, path, "-NoProfile", "-NonInteractive", "-EncodedCommand", encode(script)])
      end

      def encode(script)
        [script.encode(Encoding::UTF_16LE)].pack("m0")
      end
    end
  end
end
