# frozen_string_literal: true

module VagrantPlugins
  module Wsl2
    # Runs commands and copies files through wsl.exe.
    class Communicator < Vagrant.plugin("2", :communicator)
      UPLOAD_OPTIONS = %w[ro fmask=133 dmask=022].freeze

      def self.match?(machine)
        machine.provider_name == :wsl2
      end

      def initialize(machine)
        @machine = machine
      end

      def ready?
        driver.booted?
      end

      def execute(command, opts = nil, &block)
        opts = {
          error_check: true,
          error_class: Vagrant::Errors::VagrantError,
          error_key:   :ssh_bad_exit_status,
          good_exit:   0,
          command:     command,
          shell:       nil,
          sudo:        false
        }.merge(opts || {})

        result = driver.execute(command,
                                user:  opts[:sudo] ? "root" : username,
                                shell: opts[:shell] || @machine.config.ssh.shell, &block)

        if opts[:error_check] && !Array(opts[:good_exit]).include?(result.status)
          raise opts[:error_class], opts.merge(
            _key: opts[:error_key], stdout: result.stdout, stderr: result.stderr
          )
        end

        result.status
      end

      def sudo(command, opts = nil, &block)
        execute(command, { sudo: true }.merge(opts || {}), &block)
      end

      def test(command, opts = nil)
        execute(command, { error_check: false }.merge(opts || {})) == 0
      end

      # As with the SSH communicator: a folder is copied into `to`, or just its
      # contents when `from` ends with ".", and missing folders are created.
      def upload(from, to)
        from = from.to_s
        source = File.expand_path(from)

        if File.directory?(source)
          to = guest_join(to, File.basename(source)) unless from.end_with?(".")
          copy(from, to, source, UPLOAD_OPTIONS) do |share|
            "mkdir -p #{quote(to)} && cp -r #{share}/. #{quote(to)}"
          end
        else
          to = guest_join(to, File.basename(source)) if to.end_with?("/")
          copy(from, to, File.dirname(source), UPLOAD_OPTIONS) do |share|
            "mkdir -p #{quote(File.dirname(to))} && " \
              "cp #{share}/#{quote(File.basename(source))} #{quote(to)}"
          end
        end
      end

      def download(from, to)
        target = File.expand_path(to.to_s)
        folder, name = File.directory?(target) ? [target, nil] : File.split(target)
        copy(from, to, folder, []) { |share| "cp -r #{quote(from)} #{share}/#{(name ? quote(name) : "")}" }
      end

      private

      # Mounts a Windows folder in the guest while the user's copy command
      # runs. Works whether or not the guest mounts the Windows drives.
      def copy(from, to, folder, options)
        ids = driver.user_ids(username)
        share = "/run/vagrant-wsl2-#{Process.pid}-#{Thread.current.object_id}"
        driver.mount(folder, share, options + ["uid=#{ids[:uid]}", "gid=#{ids[:gid]}"])
        begin
          result = driver.execute(yield(share), user: username)
          return if result.success?

          raise Errors::TransferFailed, from: from, to: to, output: result.output
        ensure
          driver.unmount(share)
          driver.execute("rmdir #{share}")
        end
      end

      def driver = @machine.provider.driver

      def username = @machine.provider.username

      def quote(text) = driver.quote(text)

      def guest_join(folder, name) = "#{folder.chomp("/")}/#{name}"
    end
  end
end
