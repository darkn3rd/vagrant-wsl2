# frozen_string_literal: true

module VagrantPlugins
  module Wsl2
    # Mounts Windows folders with drvfs, the filesystem WSL uses for /mnt/c.
    class SyncedFolder < Vagrant.plugin("2", :synced_folder)
      def usable?(machine, raise_error = false)
        return true if machine.provider_name == :wsl2
        raise Vagrant::Errors::SyncedFolderUnusable, type: "drvfs" if raise_error

        false
      end

      def enable(machine, folders, _opts)
        machine.ui.info(I18n.t("vagrant_wsl2.mounting_folders"))
        folders.each_value do |data|
          machine.ui.detail("#{data[:hostpath]} => #{data[:guestpath]}")
          machine.provider.driver.mount(data[:hostpath], data[:guestpath], options(machine, data))
        end
      end

      def disable(machine, folders, _opts)
        return unless machine.state.id == :running

        folders.each_value { |data| machine.provider.driver.unmount(data[:guestpath]) }
      end

      private

      # The umask keeps folders from being world-writable, as they are in
      # /mnt/c by default: Ansible ignores an ansible.cfg in such a folder.
      # "metadata" makes chmod and chown work.
      def options(machine, data)
        ids = machine.provider.driver.user_ids(data[:owner] || machine.provider.username, data[:group])
        ["metadata", "uid=#{ids[:uid]}", "gid=#{ids[:gid]}", "umask=022", *Array(data[:mount_options])]
      end
    end
  end
end
