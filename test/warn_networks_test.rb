# frozen_string_literal: true

require "test_helper"
require "vagrant-wsl2/action/warn_networks"

class WarnNetworksTest < Minitest::Test
  def warnings(*networks)
    VagrantPlugins::Wsl2::Action::WarnNetworks.warnings(networks).map(&:first)
  end

  def test_warnings
    assert_empty warnings([:forwarded_port, { id: "ssh", guest: 22, host: 2222 }])
    assert_empty warnings([:forwarded_port, { guest: 8080, host: 8080 }])
    assert_empty warnings([:forwarded_port, { guest: 80, host: 8080, disabled: true }])
    assert_empty warnings([:forwarded_port, { guest: 80, host: 8080 }])
    assert_equal [:udp_ignored], warnings([:forwarded_port, { guest: 53, host: 5353, protocol: "udp" }])
    assert_empty warnings([:private_network, { ip: "10.0.0.2" }], [:private_network, { type: "dhcp" }])
    assert_equal [:address_ignored], warnings([:private_network, { ip: "fd00::2" }])
    assert_equal [:network_ignored], warnings([:public_network, {}])
  end
end
