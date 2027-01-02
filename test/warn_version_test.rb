# frozen_string_literal: true

require "test_helper"
require "vagrant-wsl2/action/warn_version"

class WarnVersionTest < Minitest::Test
  WarnVersion = VagrantPlugins::Wsl2::Action::WarnVersion
  Wsl = VagrantPlugins::Wsl2::Wsl
  FakeUi = Struct.new(:said) { def warn(text) = said << text }

  def setup = WarnVersion.checked = false

  def up(output)
    ui = FakeUi.new([])
    wsl = Object.new
    wsl.define_singleton_method(:run) { |*| Wsl::Result.new(0, output, "") }
    started = false
    WarnVersion.new(->(_) { started = true }, {}, wsl: wsl).call({ ui: ui })
    assert started
    ui.said
  end

  def test_an_old_version_is_reported_once
    said = up("WSL version: 2.7.11.0\nKernel version: 6.18.33.2-2\n")
    assert_equal 1, said.size
    assert_match(/wsl_old.*2\.7\.11\.0/, said.first)
    assert_empty up("WSL version: 2.7.11.0\n")
  end

  def test_a_tested_or_newer_version
    major, minor = Wsl::TESTED.split(".").map(&:to_i)
    ["#{Wsl::TESTED}.0", "#{major}.#{minor + 1}.0.0", "#{major}.#{minor + 10}.0.0"].each do |version|
      setup
      assert_empty up("WSL-Version: #{version}\n")
    end
  end

  def test_an_unknown_version
    assert_empty up("")
  end
end
