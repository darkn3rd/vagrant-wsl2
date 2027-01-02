# frozen_string_literal: true

require "test_helper"
require "vagrant-wsl2/network"

class NetworkTest < Minitest::Test
  Network = VagrantPlugins::Wsl2::Network

  def port(guest, host, **options) = [:forwarded_port, { guest: guest, host: host, **options }]

  def address(ip, **options) = [:private_network, { ip: ip, **options }]

  def test_when_a_machine_gets_its_own_network
    refute Network.own?([port(80, 80), port(22, 2222, id: "ssh"), port(53, 5353, protocol: "udp"),
                         port(80, 8080, disabled: true), address("fd00::1"), [:public_network, {}]])
    assert Network.own?([port(80, 8080)])
    assert Network.own?([address("192.168.56.11")])
    assert Network.own?([[:private_network, { type: "dhcp" }]])
  end

  def test_addresses
    networks = [address("192.168.56.11"), address("10.1.2.3", netmask: "255.255.0.0"), address("10.9.9.9", netmask: 8),
                address("fd00::1"), address("no; reboot"), address("10.0.0.1/24"), address("10.0.0.1", netmask: "x"),
                address("10.0.0.2", disabled: true), [:private_network, { type: "dhcp" }]]
    assert_equal %w[192.168.56.11=192.168.56.0/24 10.1.2.3=10.1.0.0/16 10.9.9.9=10.0.0.0/8], Network.addresses(networks)
    assert_includes Network.private(Network.addresses(networks.first(1))), %(private="192.168.56.11=192.168.56.0/24")
  end

  # Rocky Linux starts it without a PATH, and `ip` is then not found.
  def test_the_init_script_exports_its_path
    assert_match(/^export PATH=/, Network::INIT_SCRIPT)
  end
end
