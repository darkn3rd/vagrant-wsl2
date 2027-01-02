# frozen_string_literal: true

require "test_helper"
require "vagrant-wsl2/driver"

class DriverTest < Minitest::Test
  Wsl2 = VagrantPlugins::Wsl2
  Distro = Wsl2::Registry::Distro
  Result = Wsl2::Wsl::Result

  FakeRegistry = Struct.new(:distros) do
    def name(id) = distros.find { |distro| distro.id == id }&.name
  end

  # Records each wsl.exe call and answers it from the block, except for the
  # question whether the distro has its own network.
  class FakeWsl
    attr_reader :calls

    def initialize(private: false, &answer)
      @calls = []
      @private = private
      @answer = answer
    end

    def run(*args, stdin: nil)
      return Result.new(@private ? 0 : 1, "", "") if stdin == Wsl2::Network::CHECK

      @calls << [args, stdin]
      @answer&.call(args, stdin) || Result.new(0, "", "")
    end

    def run!(*args) = run(*args)
  end

  def driver(wsl, distros: [Distro.new("{1}", "box")])
    Wsl2::Driver.new("{1}", wsl: wsl, registry: FakeRegistry.new(distros), retry_delay: 0)
  end

  def test_state
    running = FakeWsl.new { Result.new(0, "Ubuntu\r\nbox\r\n", "") }
    none    = FakeWsl.new { Result.new(nil, "There are no running distributions.", "") }
    assert_equal :running, driver(running).state
    assert_equal :stopped, driver(none).state
  end

  # A distro with this machine's name but another id is someone else's.
  def test_never_touches_a_distro_with_another_id
    wsl = FakeWsl.new
    other = driver(wsl, distros: [Distro.new("{2}", "box")])
    assert_equal :not_created, other.state
    assert_raises(Wsl2::Errors::WslFailed) { other.destroy }
    assert_raises(Wsl2::Errors::WslFailed) { other.halt }
    assert_empty wsl.calls
  end

  def test_a_machine_without_an_id_is_not_created
    wsl = FakeWsl.new
    none = Wsl2::Driver.new(nil, wsl: wsl, registry: FakeRegistry.new([]), retry_delay: 0)
    assert_raises(Vagrant::Errors::VMNotCreatedError) { none.execute("true") }
    assert_empty wsl.calls
  end

  def test_booted_does_not_start_a_stopped_distro
    wsl = FakeWsl.new { Result.new(nil, "", "") }
    refute driver(wsl).booted?
    assert_equal [[%w[--list --running --quiet], nil]], wsl.calls
  end

  def test_execute_sends_the_command_on_stdin
    wsl = FakeWsl.new
    driver(wsl).execute("echo 'é' \"$HOME\"", user: "vagrant", shell: "bash -l")
    args, stdin = wsl.calls.last
    assert_equal ["-d", "box", "-u", "vagrant"], args.first(4)
    assert_equal [stdin.bytesize.to_s, "bash -l"], args.last(2)
    assert_equal "echo 'é' \"$HOME\"".b, stdin
  end

  def test_commands_enter_the_distros_own_network
    wsl = FakeWsl.new(private: true)
    own = driver(wsl)
    enter = ["-d", "box", "-u", "root", "--exec", "sh", "-c", Wsl2::Network::ENTER, "sh", "vagrant"]
    own.execute("id", user: "vagrant")
    assert_equal enter, wsl.calls.last.first.first(10)
    assert_equal enter, own.shell_args("vagrant").first(10)
    assert_equal enter, own.command_args("id", user: "vagrant", shell: "sh").first(10)
    own.execute("id", user: "vagrant", shared: true)
    assert_equal ["-d", "box", "-u", "vagrant"], wsl.calls.last.first.first(4)
    refute_includes Wsl2::Network::ENTER, "\n"
  end

  def test_configure_network
    changed = ->(private) { FakeWsl.new(private: private) { |_, stdin| Result.new(0, "changed\n", "") unless stdin.nil? || stdin.start_with?("cat ") } }
    wsl = changed.call(true)
    assert_nil driver(wsl).configure_network(private: true)
    assert_equal ["--terminate", "box"], wsl.calls.last.first
    assert_match(/failed/, driver(changed.call(false)).configure_network(private: true))

    wsl = FakeWsl.new
    assert_nil driver(wsl).configure_network(private: false)
    assert_equal [Wsl2::Network::SHARED], wsl.calls.map(&:last)

    wsl = FakeWsl.new { |_, stdin| Result.new(3, "", "no ip\n") if stdin == Wsl2::Network.private }
    assert_equal "no ip", driver(wsl).configure_network(private: true)
    assert_equal Wsl2::Network::SHARED, wsl.calls.last.last
  end

  def test_configure_network_stops_when_the_address_is_taken
    wsl = FakeWsl.new { |_, stdin| Result.new(0, "192.168.56.11\n", "") if stdin&.start_with?("cat ") }
    error = assert_raises(Wsl2::Errors::AddressInUse) do
      driver(wsl).configure_network(private: true, addresses: ["192.168.56.11=192.168.56.0/24"])
    end
    assert_equal({ ip: "192.168.56.11" }, error.extra_data)
    assert_equal ["--terminate", "box"], wsl.calls.last.first
  end

  def test_addresses
    out = "13: eth0    inet 172.29.81.134/32 scope global eth0\\       valid_lft forever\n" \
          "13: eth0    inet 192.168.57.11/32 scope global eth0\\       valid_lft forever\n"
    assert_equal %w[172.29.81.134 192.168.57.11], driver(FakeWsl.new { Result.new(0, out, "") }).addresses
  end

  def test_forwarded
    out = "vagrant-wsl2-forward-8080.socket loaded active listening Port 8080\nvagrant-wsl2-forward-443.socket loaded\n"
    assert_equal [8080, 443], driver(FakeWsl.new { Result.new(0, out, "") }).forwarded
  end

  def test_execute_raises_when_wsl_itself_fails
    wsl = FakeWsl.new { Result.new(nil, "User not found.", "") }
    assert_raises(Wsl2::Errors::WslFailed) { driver(wsl).execute("true") }
  end

  def test_execute_tries_again_when_wsl_briefly_loses_the_distro
    answers = [Result.new(nil, "Error code: Wsl/Service/ReadDistroConfig/WSL_E_DISTRO_NOT_FOUND", ""),
               Result.new(0, "ok", "")]
    wsl = FakeWsl.new { answers.shift }
    assert_equal "ok", driver(wsl).execute("true").stdout

    never = FakeWsl.new { Result.new(nil, "WSL_E_DISTRO_NOT_FOUND", "") }
    assert_raises(Wsl2::Errors::WslFailed) { driver(never).execute("true") }
    assert_equal Wsl2::Driver::NOT_FOUND_RETRIES + 1, never.calls.size
  end

  def test_halt_and_destroy_try_again_too
    { halt: "--terminate", destroy: "--unregister" }.each do |action, option|
      answers = [Result.new(nil, "WSL_E_DISTRO_NOT_FOUND", ""), Result.new(0, "", "")]
      wsl = FakeWsl.new { answers.shift }
      driver(wsl).public_send(action)
      assert_equal [[option, "box"]] * 2, wsl.calls.map(&:first)

      never = FakeWsl.new { Result.new(nil, "WSL_E_DISTRO_NOT_FOUND", "") }
      assert_raises(Wsl2::Errors::WslFailed) { driver(never).public_send(action) }
      assert_equal Wsl2::Driver::NOT_FOUND_RETRIES + 1, never.calls.size

      other = FakeWsl.new { Result.new(1, "", "Access is denied.") }
      assert_raises(Wsl2::Errors::WslFailed) { driver(other).public_send(action) }
      assert_equal 1, other.calls.size
    end
  end

  def test_user_ids
    ids = ->(out, *who) { driver(FakeWsl.new { Result.new(0, out, "") }).user_ids(*who) }
    assert_equal({ uid: "1000", gid: "33" }, ids.call("uid=1000\ngid=33\n", "vagrant", "www-data"))

    error = assert_raises(Wsl2::Errors::IdNotFound) { ids.call("uid=\ngid=33\n", "deploy", "www-data") }
    assert_equal({ kind: "user", name: "deploy" }, error.extra_data)
    error = assert_raises(Wsl2::Errors::IdNotFound) { ids.call("uid=1000\ngid=\n", "vagrant", "web") }
    assert_equal({ kind: "group", name: "web" }, error.extra_data)
  end

  def test_import_returns_the_id_or_raises
    assert_equal "{1}", driver(FakeWsl.new).import("BOX", "C:/dir", "C:/image")
    assert_raises(Wsl2::Errors::ImportedIdNotFound) do
      driver(FakeWsl.new, distros: []).import("box", "C:/dir", "C:/image")
    end
  end

  def test_configure_only_stops_the_distro_for_a_change
    wsl = FakeWsl.new { |_, stdin| Result.new(0, "[user]\ndefault=vagrant\n", "") if stdin&.start_with?("cat") }
    driver(wsl).configure("user" => { "default" => "vagrant" })
    assert_equal 1, wsl.calls.size

    driver(wsl).configure("user" => { "default" => "joe" })
    assert_equal ["--terminate", "box"], wsl.calls.last.first
  end
end
