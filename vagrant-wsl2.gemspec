# frozen_string_literal: true

require_relative "lib/vagrant-wsl2/version"

Gem::Specification.new do |spec|
  spec.name          = "vagrant-wsl2"
  spec.version       = VagrantPlugins::Wsl2::VERSION
  spec.authors       = ["Joaquin Menchaca"]
  spec.license       = "MIT"
  spec.summary       = "Vagrant provider for WSL2 distros on Windows"
  spec.description   = "Runs Vagrant machines as WSL2 distros on Windows, Home edition included, " \
                       "from wsl2 boxes, the Microsoft distro catalog or .wsl files."
  spec.homepage      = "https://github.com/darkn3rd/vagrant-wsl2"
  spec.required_ruby_version = ">= 3.0"

  spec.metadata = {
    "source_code_uri"       => spec.homepage,
    "bug_tracker_uri"       => "#{spec.homepage}/issues",
    "changelog_uri"         => "#{spec.homepage}/releases",
    "rubygems_mfa_required" => "true"
  }

  spec.files = Dir["lib/**/*", "locales/**/*", "README.md", "LICENSE"]
  spec.require_paths = ["lib"]
end
