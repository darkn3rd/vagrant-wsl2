# frozen_string_literal: true

module VagrantPlugins
  module Wsl2
    # The distros registered for this Windows user. WSL keeps them in the
    # registry, one key per distro named with its GUID. wsl.exe has no command
    # that lists the GUIDs.
    module Registry
      KEY = 'Software\Microsoft\Windows\CurrentVersion\Lxss'

      Distro = Struct.new(:id, :name)

      module_function

      def distros
        require "win32/registry"

        found = []
        Win32::Registry::HKEY_CURRENT_USER.open(KEY) do |lxss|
          lxss.each_key do |id, _|
            next unless id.start_with?("{")

            name = lxss.open(id) { |key| read(key, "DistributionName") }
            found << Distro.new(id, name) if name
          end
        end
        found
      rescue Win32::Registry::Error
        [] # WSL has never had a distro for this user
      end

      def read(key, value)
        key[value].encode(Encoding::UTF_8)
      rescue Win32::Registry::Error
        nil
      end
    end
  end
end
