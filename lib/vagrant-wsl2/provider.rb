# frozen_string_literal: true

require "vagrant/util/platform"

require_relative "driver"

module VagrantPlugins
  module Wsl2
    class Provider < Vagrant.plugin("2", :provider)
      def self.usable?(raise_error = false)
        error = if !Vagrant::Util::Platform.windows? then Errors::UnsupportedHost
                elsif !Wsl.available? then Errors::WslNotFound
                end
        raise error if error && raise_error

        error.nil?
      end

      def self.installed?
        usable?
      end

      def initialize(machine)
        @machine = machine
        # Every WSL2 distro shares one network, so their SSH servers would
        # compete for port 22, and most WSL images don't have one. wsl.exe
        # runs commands in a guest without either.
        @machine.config.vm.communicator ||= :wsl2
      end

      def action(name)
        method = "action_#{name}"
        Action.send(method) if Action.respond_to?(method)
      end

      def driver
        @driver ||= Driver.new(@machine.id)
      end

      def machine_id_changed
        @driver = nil
      end

      def username
        @machine.config.ssh.username || @machine.config.ssh.default.username
      end

      # Nothing here connects over SSH, but Vagrant's provisioners take the
      # username from this.
      def ssh_info
        return nil unless state.id == :running

        { host: "127.0.0.1", port: @machine.config.ssh.guest_port || 22, username: username }
      end

      def state
        id = @machine.id.nil? ? :not_created : driver.state
        short = I18n.t("vagrant_wsl2.states.short_#{id}")
        long  = I18n.t("vagrant_wsl2.states.long_#{id}")
        Vagrant::MachineState.new(id, short, long)
      end

      def to_s
        id = @machine.id.nil? ? "new" : @machine.id
        "WSL2 (#{id})"
      end
    end
  end
end
