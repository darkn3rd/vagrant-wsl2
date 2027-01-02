# frozen_string_literal: true

require "test_helper"
require "vagrant-wsl2/action/add_routes"

class AddRoutesTest < Minitest::Test
  AddRoutes = VagrantPlugins::Wsl2::Action::AddRoutes
  WindowsRoute = VagrantPlugins::Wsl2::WindowsRoute

  ROUTES = <<~TEXT
    1 127.0.0.0/8 Local Loopback Pseudo-Interface 1
    27 224.0.0.0/4 Local vEthernet (WSL (Hyper-V firewall))
    27 10.5.0.0/16 NetMgmt vEthernet (WSL (Hyper-V firewall))
    27 172.29.16.1/32 Local vEthernet (WSL (Hyper-V firewall))
    16 192.168.56.0/24 Local Ethernet 3
    27 172.29.16.0/20 Local vEthernet (WSL (Hyper-V firewall))
    19 0.0.0.0/0 NetMgmt Ethernet
    30 128.0.0.0/1 NetMgmt VPN
  TEXT

  class FakeWindows
    attr_reader :added, :reads

    def initialize(text, allow: true)
      @text = text
      @allow = allow
      @added = []
      @reads = 0
    end

    def list
      @reads += 1
      WindowsRoute.parse(@text)
    end

    def find(...) = WindowsRoute.find(...)
    def wsl_range(...) = WindowsRoute.wsl_range(...)

    def add(subnet, interface)
      @added << [subnet, interface]
      @text += "#{interface} #{subnet} NetMgmt vEthernet (WSL)\n" if @allow
    end
  end

  class FakeUi
    attr_reader :said

    def initialize = @said = []
    %i[warn info detail].each { |level| define_method(level) { |text| @said << "#{level} #{text}" } }
  end

  def setup = AddRoutes.unreachable.clear

  def up(ip, windows, route: true, private: true, present: [ip])
    driver = Struct.new(:private?, :addresses).new(private, present)
    vm = Struct.new(:networks).new([[:private_network, { ip: ip }]])
    machine = Struct.new(:config, :provider, :provider_config)
                    .new(Struct.new(:vm).new(vm), Struct.new(:driver).new(driver), Struct.new(:route).new(route))
    ui = FakeUi.new
    started = false
    AddRoutes.new(->(_) { started = true }, {}, windows: windows).call({ machine: machine, ui: ui })
    assert started
    ui.said
  end

  def test_adds_one_route_for_a_subnet
    windows = FakeWindows.new(ROUTES)
    adding, ready = up("192.168.57.11", windows)
    assert_match(%r{info .*route_adding.*172\.29\.16\.0/20}, adding)
    assert_match(/detail .*route_ready/, ready)
    assert_match(/route_ready/, up("192.168.57.12", windows).join)
    assert_equal [["192.168.57.0/24", 27]], windows.added
  end

  def test_an_address_in_the_range_of_wsl
    windows = FakeWindows.new(ROUTES)
    [true, false].each { |route| assert_match(/\Adetail .*route_ready/, up("172.29.30.11", windows, route: route).join) }
    assert_empty windows.added
  end

  def test_explains_once_without_the_setting
    windows = FakeWindows.new(ROUTES)
    assert_match(%r{\Adetail .*route_missing.*172\.29\.16\.0/20}, up("192.168.57.11", windows, route: false).join)
    assert_empty up("192.168.57.12", windows, route: false)
    assert_empty windows.added
  end

  def test_a_machine_with_the_setting_after_one_without_it
    windows = FakeWindows.new(ROUTES)
    assert_match(/route_missing/, up("192.168.57.11", windows, route: false).join)
    assert_match(/route_adding.*route_ready/, up("192.168.57.12", windows).join)
    assert_equal [["192.168.57.0/24", 27]], windows.added
  end

  def test_says_nothing_more_without_the_setting_after_a_refusal
    windows = FakeWindows.new(ROUTES, allow: false)
    assert_match(/route_not_added/, up("192.168.57.11", windows).join)
    assert_empty up("192.168.57.12", windows, route: false)
  end

  def test_an_address_that_needs_a_reload
    windows = FakeWindows.new(ROUTES)
    %w[192.168.57.11 172.29.30.11].each do |ip|
      assert_match(/\Awarn .*address_needs_reload.*#{ip}/, up(ip, windows, present: ["172.29.18.4"]).join)
    end
    assert_equal 0, windows.reads
    assert_empty windows.added
    assert_match(/route_ready/, up("192.168.57.12", windows).join)
  end

  def test_nothing_to_say_without_a_network_of_its_own
    windows = FakeWindows.new(ROUTES)
    assert_empty up("192.168.57.11", windows, private: false)
    assert_equal 0, windows.reads
  end

  def test_another_adapter_has_the_subnet
    windows = FakeWindows.new(ROUTES)
    assert_match(/\Awarn .*route_conflict.*Ethernet 3/, up("192.168.56.11", windows).join)
    assert_empty windows.added
  end

  def test_asks_once_when_refused
    windows = FakeWindows.new(ROUTES, allow: false)
    assert_match(/warn .*route_not_added/, up("192.168.57.11", windows).last)
    assert_empty up("192.168.57.12", windows)
    assert_equal 1, windows.added.size
  end

  def test_no_wsl_adapter
    windows = FakeWindows.new("19 0.0.0.0/0 NetMgmt Ethernet\n")
    assert_match(/\Awarn .*route_not_added/, up("192.168.57.11", windows).join)
    assert_empty windows.added
  end
end
