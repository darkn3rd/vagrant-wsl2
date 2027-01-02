# frozen_string_literal: true

require "pathname"
require "vagrant/action/builder"

module VagrantPlugins
  module Wsl2
    module Action
      include Vagrant::Action::Builtin

      action_root = Pathname.new(File.expand_path("action", __dir__))
      autoload :AddRoutes,       action_root.join("add_routes")
      autoload :Destroy,         action_root.join("destroy")
      autoload :EnsureUser,      action_root.join("ensure_user")
      autoload :ForwardPorts,    action_root.join("forward_ports")
      autoload :Halt,            action_root.join("halt")
      autoload :Import,          action_root.join("import")
      autoload :IsUp,            action_root.join("is_up")
      autoload :RequireRunning,  action_root.join("require_running")
      autoload :Shell,           action_root.join("shell")
      autoload :ShellRun,        action_root.join("shell_run")
      autoload :Start,           action_root.join("start")
      autoload :UsesBox,         action_root.join("uses_box")
      autoload :WarnNetworks,    action_root.join("warn_networks")
      autoload :WarnVersion,     action_root.join("warn_version")

      def self.builder
        Vagrant::Action::Builder.new
      end

      def self.message(key)
        I18n.t("vagrant_wsl2.#{key}")
      end

      # Warns about an old WSL first, because that can be why the import fails.
      def self.action_up
        builder.tap do |b|
          b.use ConfigValidate
          b.use WarnVersion
          b.use Call, UsesBox do |env, b2|
            b2.use HandleBox if env[:result]
            b2.use BoxCheckOutdated if env[:result]
          end
          b.use Call, IsState, :not_created do |env, b2|
            b2.use Import if env[:result]
          end
          b.use action_start
        end
      end

      # A running machine still gets provisioners that are due, and the folders
      # that an interrupted `vagrant up` didn't mount.
      def self.action_start
        builder.tap do |b|
          b.use Call, IsUp do |env, b2|
            if env[:result]
              b2.use Message, message("already_running")
              b2.use Provision
              b2.use SyncedFolders
              b2.use EnsureUser
              b2.use AddRoutes
              b2.use ForwardPorts
              b2.use WaitForCommunicator, [:running]
              next
            end

            b2.use Provision
            b2.use SyncedFolderCleanup
            b2.use SyncedFolders
            b2.use WarnNetworks
            b2.use EnsureUser
            b2.use AddRoutes
            b2.use ForwardPorts
            b2.use Start
            b2.use WaitForCommunicator, [:running]
          end
        end
      end

      def self.action_halt
        created_only do |b|
          b.use Call, IsState, :stopped do |env, b2|
            if env[:result]
              b2.use Message, message("already_stopped")
            else
              b2.use Halt
            end
          end
        end
      end

      def self.action_reload
        created_only do |b|
          b.use WarnVersion
          b.use action_halt
          b.use action_start
        end
      end

      def self.action_destroy
        created_only do |b|
          b.use Call, DestroyConfirm do |env, b2|
            if env[:result]
              b2.use ProvisionerCleanup, :before
              b2.use Destroy
              b2.use SyncedFolderCleanup
            else
              b2.use Message, message("will_not_destroy")
            end
          end
        end
      end

      def self.action_provision
        running_only { |b| b.use Provision }
      end

      def self.action_ssh
        session { |b| b.use Shell }
      end

      def self.action_ssh_run
        session { |b| b.use ShellRun }
      end

      def self.session
        builder.tap do |b|
          b.use ConfigValidate
          b.use RequireRunning
          yield b
        end
      end

      def self.created_only
        builder.tap do |b|
          b.use ConfigValidate
          b.use Call, IsState, :not_created do |env, b2|
            if env[:result]
              b2.use Message, message("not_created")
            else
              yield b2
            end
          end
        end
      end

      def self.running_only
        created_only do |b|
          b.use Call, IsState, :running do |env, b2|
            if env[:result]
              yield b2
            else
              b2.use Message, message("not_running")
            end
          end
        end
      end
    end
  end
end
