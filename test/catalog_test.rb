# frozen_string_literal: true

require "test_helper"
require "vagrant-wsl2/catalog"

class CatalogTest < Minitest::Test
  Errors = VagrantPlugins::Wsl2::Errors
  SHA = "ab" * 32

  def distro(name, default: false, sha: SHA, arm: true)
    entry = { "Name" => name, "Default" => default,
              "Amd64Url" => { "Url" => "https://example.com/#{name}-amd64.wsl", "Sha256" => sha } }
    entry["Arm64Url"] = { "Url" => "https://example.com/#{name}-arm64.wsl", "Sha256" => sha } if arm
    entry
  end

  def catalog
    json = JSON.generate(
      "ModernDistributions" => {
        "Fedora" => [distro("FedoraLinux-44"), distro("FedoraLinux-45", default: true)],
        "SUSE"   => [distro("SLE", sha: "0x#{SHA.upcase}", arm: false)],
        "Broken" => [distro("NoHash", sha: "")]
      },
      "Distributions" => [{ "Name" => "OracleLinux_9_5" }]
    )
    VagrantPlugins::Wsl2::Catalog.new(json, url: "u")
  end

  def test_finds_a_distro_for_the_architecture
    assert_equal "https://example.com/FedoraLinux-44-arm64.wsl", catalog.find("fedoralinux-44", "arm64").url
  end

  def test_a_flavor_is_its_default_distro
    assert_equal "FedoraLinux-45", catalog.find("Fedora", "amd64").name
  end

  def test_hash_with_0x
    assert_equal SHA, catalog.find("SLE", "amd64").sha256
  end

  def test_errors
    assert_raises(Errors::DistroArch) { catalog.find("SLE", "arm64") }
    assert_raises(Errors::DistroLegacy) { catalog.find("OracleLinux_9_5", "amd64") }
    assert_raises(Errors::DistroUnknown) { catalog.find("Gentoo", "amd64") }
    assert_raises(Errors::CatalogInvalid) { catalog.find("NoHash", "amd64") }
    assert_raises(Errors::CatalogInvalid) { VagrantPlugins::Wsl2::Catalog.new("<html>") }
    assert_raises(Errors::CatalogInvalid) { VagrantPlugins::Wsl2::Catalog.new("[]") }
  end
end
