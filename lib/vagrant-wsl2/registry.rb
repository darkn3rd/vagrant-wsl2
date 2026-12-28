# frozen_string_literal: true

module VagrantPlugins
  module Wsl2
    # The distros registered for this Windows user. WSL keeps them in the
    # registry, one key per distro named with its GUID. wsl.exe has no command
    # that lists the GUIDs.
    module Registry
      KEY = 'Software\Microsoft\Windows\CurrentVersion\Lxss'

      # ERROR_FILE_NOT_FOUND and ERROR_KEY_DELETED
      GONE = [2, 1018].freeze

      Distro = Struct.new(:id, :name)

      module_function

      # Leaves out a distro that can't be read, such as one that is being
      # unregistered right now.
      def distros(root = current_user)
        open_lxss(root) do |lxss|
          ids = []
          lxss.each_key { |id, _| ids << id if id.start_with?("{") }
          ids.filter_map do |id|
            Distro.new(id, read_name(lxss, id))
          rescue Win32::Registry::Error
            nil
          end
        end || []
      end

      # The name of one distro, or nil when it isn't registered. Any other
      # failure is raised: taken for "not registered", it would make Vagrant
      # create the machine again.
      def name(id, root = current_user)
        open_lxss(root) { |lxss| read_name(lxss, id) }
      rescue Win32::Registry::Error => e
        raise unless GONE.include?(e.code)
      end

      # Returns nil when the key doesn't exist: WSL has never had a distro for
      # this user.
      def open_lxss(root)
        lxss = begin
          root.open(KEY)
        rescue Win32::Registry::Error => e
          raise unless GONE.include?(e.code)

          return nil
        end
        begin
          yield lxss
        ensure
          lxss.close
        end
      end

      def read_name(lxss, id)
        lxss.open(id) { |key| key["DistributionName"].encode(Encoding::UTF_8) }
      end

      def current_user
        require "win32/registry"

        Win32::Registry::HKEY_CURRENT_USER
      end
    end
  end
end
