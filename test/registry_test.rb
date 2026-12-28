# frozen_string_literal: true

require "test_helper"
require "vagrant-wsl2/registry"

begin
  require "win32/registry"
rescue LoadError
  nil
end

class RegistryTest < Minitest::Test
  Registry = VagrantPlugins::Wsl2::Registry
  ACCESS_DENIED = 5

  # A registry key. A subkey that is a number fails to open with that code.
  class FakeKey
    def initialize(keys = {}, values = {})
      @keys = keys
      @values = values
    end

    def open(name)
      key = @keys.fetch(name, 2)
      raise Win32::Registry::Error, key if key.is_a?(Integer)

      block_given? ? yield(key) : key
    end

    def each_key(&block) = @keys.each_key { |name| block.call(name, 0) }

    def [](name) = @values.fetch(name) { raise Win32::Registry::Error, 2 }

    def close; end
  end

  def setup
    skip "needs Windows" unless defined?(Win32::Registry)
  end

  def root(keys) = FakeKey.new(Registry::KEY => FakeKey.new(keys))

  def distro(name) = FakeKey.new({}, "DistributionName" => name)

  def test_distros_skips_only_what_it_cannot_read
    keys = { "{1}" => 1018, "{2}" => distro("box"), "{3}" => FakeKey.new, "{4}" => ACCESS_DENIED, "AppxInfo" => 2 }
    assert_equal [Registry::Distro.new("{2}", "box")], Registry.distros(root(keys))
  end

  def test_no_distro_was_ever_registered
    assert_equal [], Registry.distros(FakeKey.new)
    assert_nil Registry.name("{1}", FakeKey.new)
  end

  def test_only_a_missing_key_means_not_registered
    keys = { "{1}" => distro("box"), "{2}" => 1018, "{3}" => ACCESS_DENIED }
    assert_equal "box", Registry.name("{1}", root(keys))
    assert_nil Registry.name("{2}", root(keys))
    assert_nil Registry.name("{9}", root(keys))
    assert_raises(Win32::Registry::Error) { Registry.name("{3}", root(keys)) }
    assert_raises(Win32::Registry::Error) { Registry.distros(FakeKey.new(Registry::KEY => ACCESS_DENIED)) }
  end
end
