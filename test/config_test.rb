# frozen_string_literal: true

require "test_helper"
require "vagrant-wsl2/config"

class ConfigTest < Minitest::Test
  def errors(**settings)
    config(**settings).validate(nil)["WSL2 Provider"]
  end

  def config(**settings)
    VagrantPlugins::Wsl2::Config.new.tap do |c|
      settings.each { |key, value| c.public_send("#{key}=", value) }
      c.finalize!
    end
  end

  def test_defaults_are_valid_and_use_the_box
    assert_empty errors
    assert config.box?
    refute config(distro: "Debian").box?
  end

  def test_rejects
    refute_empty errors(distro: "Debian", image: "a.wsl")
    refute_empty errors(name: "a b")
    refute_empty errors(name: "-d")
    refute_empty errors(image_checksum: "abc")
    refute_empty errors(systemd: "yes")
    refute_empty errors(route: "192.168.57.0/24")
    refute_empty errors(conf: { "boot" => "x" })
    refute_empty errors(conf: { "boot" => { "command" => "a\nb" } })
  end
end
