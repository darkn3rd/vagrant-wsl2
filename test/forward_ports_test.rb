# frozen_string_literal: true

require "test_helper"
require "vagrant-wsl2/errors"
require "vagrant-wsl2/action/forward_ports"

class ForwardPortsTest < Minitest::Test
  Wsl2 = VagrantPlugins::Wsl2
  ForwardPorts = Wsl2::Action::ForwardPorts

  class FakeDriver
    attr_accessor :private, :state, :forwarded
    attr_reader :calls

    def initialize(private: true, state: :stopped, forwarded: [])
      @private = private
      @state = state
      @forwarded = forwarded
      @calls = []
    end

    def private? = @private
    def forward(*args) = @calls << args
  end

  class FakeUi
    attr_reader :warnings

    def initialize = @warnings = []
    def warn(text) = @warnings << text
    def info(_text) = nil
    def detail(_text) = nil
  end

  # taken: ports in use before the distro starts. Forwarded ones are after.
  def up(networks, driver: FakeDriver.new, taken: [], **env)
    vm = Struct.new(:networks, :usable_port_range).new(networks, 2200..2202)
    provider = Struct.new(:driver).new(driver)
    machine = Struct.new(:config, :provider).new(Struct.new(:vm).new(vm), provider)
    in_use = ->(port) { taken.include?(port) || driver.calls.any? { |call| call[1] == port } }
    ui = FakeUi.new
    started = false
    ForwardPorts.new(->(_) { started = true }, {}, in_use: in_use, delay: 0)
                .call({ machine: machine, ui: ui, **env })
    assert started
    [driver.calls, ui.warnings]
  end

  def port(guest, host, **options) = [:forwarded_port, { guest: guest, host: host, **options }]

  def test_forwards_every_port_once_a_number_changes
    assert_equal [[[8080, 8080, "127.0.0.1:80"], [3000, 3000, "127.0.0.1:3000"]], []],
                 up([port(80, 8080), port(3000, 3000), port(22, 2222, id: "ssh")])
  end

  def test_leaves_the_network_alone_when_no_number_changes
    assert_equal [[], []], up([port(80, 80)], taken: [80])
  end

  # Nothing in its own network is on the Windows localhost by itself.
  def test_forwards_an_unchanged_number_from_a_private_network
    calls, = up([port(80, 80), [:private_network, { ip: "192.168.56.11" }]])
    assert_equal [[80, 80, "127.0.0.1:80"]], calls
  end

  def test_a_port_in_use
    driver = FakeDriver.new
    error = assert_raises(Wsl2::Errors::PortInUse) { up([port(80, 8080)], driver: driver, taken: [8080]) }
    assert_equal({ host: 8080, guest: 80 }, error.extra_data)
    assert_empty driver.calls

    calls, = up([port(80, 8080, auto_correct: true), port(81, 2200)], taken: [8080, 2201])
    assert_equal [[8080, 2202, "127.0.0.1:80"], [2200, 2200, "127.0.0.1:81"]], calls
  end

  def test_up_on_a_running_machine_only_adds_what_is_missing
    driver = FakeDriver.new(state: :running, forwarded: [8080])
    calls, = up([port(80, 8080), port(81, 8081)], driver: driver, taken: [8080])
    assert_equal [[8081, 8081, "127.0.0.1:81"]], calls
  end

  def test_says_why_nothing_is_forwarded
    shared = -> { FakeDriver.new(private: false) }
    calls, warnings = up([port(80, 8080)], driver: shared.call, wsl2_network_blocked: "no ip")
    assert_empty calls
    assert_match(/network_blocked.*no ip/, warnings.first)
    _, warnings = up([port(80, 8080)], driver: shared.call)
    assert_match(/network_needs_reload/, warnings.first)
  end
end
