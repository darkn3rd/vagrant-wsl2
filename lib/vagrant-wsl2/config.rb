# frozen_string_literal: true

module VagrantPlugins
  module Wsl2
    class Config < Vagrant.plugin("2", :config)
      CATALOG_URL = "https://raw.githubusercontent.com/microsoft/WSL/master/distributions/DistributionInfo.json"
      NAME = /\A[a-zA-Z0-9][a-zA-Z0-9._-]*\z/

      # Create the machine from this distro in Microsoft's catalog instead of
      # from config.vm.box: a name `wsl --list --online` shows.
      attr_accessor :distro
      # Create the machine from this .wsl or root filesystem tar file, a path
      # or URL, instead of from config.vm.box.
      attr_accessor :image
      # SHA256 of wsl.image. A URL is only cached when this is set.
      attr_accessor :image_checksum
      # Name to register the distro under in WSL. When nil it is made from
      # the project folder and the machine name.
      attr_accessor :name
      # Folder for the distro's virtual disk. When nil it goes under .vagrant.
      attr_accessor :install_dir
      # Run systemd as init. When nil the image decides.
      attr_accessor :systemd
      # More settings for the guest's /etc/wsl.conf:
      # { "section" => { "key" => value } }.
      attr_accessor :conf
      # Catalog that wsl.distro is looked up in.
      attr_accessor :catalog_url
      # Add routes to the private_network addresses in Windows.
      attr_accessor :route

      def initialize
        @distro         = UNSET_VALUE
        @image          = UNSET_VALUE
        @image_checksum = UNSET_VALUE
        @name           = UNSET_VALUE
        @install_dir    = UNSET_VALUE
        @systemd        = UNSET_VALUE
        @conf           = UNSET_VALUE
        @catalog_url    = UNSET_VALUE
        @route          = UNSET_VALUE
      end

      def finalize!
        @distro         = nil if @distro == UNSET_VALUE
        @image          = nil if @image == UNSET_VALUE
        @image_checksum = nil if @image_checksum == UNSET_VALUE
        @name           = nil if @name == UNSET_VALUE
        @install_dir    = nil if @install_dir == UNSET_VALUE
        @systemd        = nil if @systemd == UNSET_VALUE
        @conf           = {} if @conf == UNSET_VALUE
        @catalog_url    = CATALOG_URL if @catalog_url == UNSET_VALUE
        @route          = false if @route == UNSET_VALUE
      end

      # Whether the machine comes from config.vm.box.
      def box?
        @distro.nil? && @image.nil?
      end

      def validate(_machine)
        errors = _detected_errors

        errors << "wsl2.distro and wsl2.image can't both be set" if @distro && @image
        errors << "wsl2.name may only have letters, digits, '.', '_' and '-'" \
          unless @name.nil? || @name.to_s.match?(NAME)
        errors << "wsl2.image_checksum must be a SHA256 in hex" \
          unless @image_checksum.nil? || @image_checksum.to_s.match?(/\A\h{64}\z/)
        errors << "wsl2.systemd must be true, false or nil" \
          unless [true, false, nil].include?(@systemd)
        errors << "wsl2.route must be true or false" unless [true, false].include?(@route)
        errors << "wsl2.conf must look like { \"section\" => { \"key\" => value } }, " \
                  "each value on one line" unless conf_valid?

        { "WSL2 Provider" => errors }
      end

      private

      def conf_valid?
        @conf.is_a?(Hash) && @conf.values.all? do |settings|
          settings.is_a?(Hash) && settings.none? { |k, v| "#{k}#{v}".match?(/[\r\n]/) }
        end
      end
    end
  end
end
