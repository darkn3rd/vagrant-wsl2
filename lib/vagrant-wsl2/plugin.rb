# frozen_string_literal: true

module VagrantPlugins
  module Wsl2
    class Plugin < Vagrant.plugin("2")
      name "wsl2"
      description <<-DESC
        Provider that runs machines as WSL2 distros on Windows.
      DESC

      config(:wsl2, :provider) do
        require_relative "config"
        Config
      end

      # box_optional: a machine can come from wsl.distro or wsl.image instead.
      # Priority 3 keeps VirtualBox (6) and Hyper-V (4) ahead of it as the
      # default for Vagrantfiles that don't mention wsl2.
      provider(:wsl2, box_format: "wsl2", box_optional: true, priority: 3) do
        setup_i18n
        require_relative "provider"
        Provider
      end

      communicator(:wsl2) do
        setup_i18n
        require_relative "communicator"
        Communicator
      end

      # Ahead of smb (7), rsync (5) and nfs (5). Only usable with :wsl2.
      synced_folder(:drvfs, 8) do
        setup_i18n
        require_relative "synced_folder"
        SyncedFolder
      end

      def self.setup_i18n
        return if @i18n_loaded

        I18n.load_path << File.expand_path("locales/en.yml", Wsl2.source_root)
        I18n.reload!
        @i18n_loaded = true
      end
    end
  end
end
