# frozen_string_literal: true

require "pathname"

module VagrantPlugins
  # Not named WSL2: the vagrant-wsl2-provider gem already uses that module.
  module Wsl2
    lib_path = Pathname.new(File.expand_path("vagrant-wsl2", __dir__))
    autoload :Action, lib_path.join("action")
    autoload :Errors, lib_path.join("errors")

    # Root of the gem, used to find the locale files.
    def self.source_root
      @source_root ||= Pathname.new(File.expand_path("..", __dir__))
    end
  end
end

begin
  require "vagrant"
rescue LoadError
  raise "The vagrant-wsl2 plugin must be run within Vagrant."
end

require "vagrant-wsl2/plugin"
