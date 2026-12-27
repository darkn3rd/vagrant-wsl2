# frozen_string_literal: true

require "json"

require_relative "errors"

module VagrantPlugins
  module Wsl2
    # Microsoft's catalog of WSL distros, DistributionInfo.json: the list
    # behind `wsl --list --online` and `wsl --install <distro>`.
    class Catalog
      Entry = Struct.new(:name, :url, :sha256)

      ARCH_KEYS = { "amd64" => "Amd64Url", "arm64" => "Arm64Url" }.freeze

      def initialize(json, url: nil)
        @url = url
        data = JSON.parse(json)
        @flavors = data.fetch("ModernDistributions")
        @legacy  = data.fetch("Distributions", []).map { |distro| distro["Name"] }
      rescue JSON::ParserError, KeyError, TypeError, NoMethodError => e
        raise Errors::CatalogInvalid, url: url, message: e.message
      end

      # name is a distro ("Ubuntu-24.04") or a flavor, which stands for its
      # default distro ("Fedora"), as with wsl --install.
      def find(name, arch)
        distro = distros.find { |d| d["Name"].casecmp?(name) } || flavor_default(name)
        unless distro
          raise Errors::DistroLegacy, name: name if @legacy.any? { |n| n.casecmp?(name) }

          raise Errors::DistroUnknown, name: name, url: @url, names: names.join(", ")
        end

        source = distro[ARCH_KEYS.fetch(arch, arch)]
        raise Errors::DistroArch, name: distro["Name"], arch: arch unless source

        # Some entries write the hash with a leading 0x.
        sha256 = source["Sha256"].to_s.downcase.delete_prefix("0x")
        unless sha256.match?(/\A\h{64}\z/)
          raise Errors::CatalogInvalid, url: @url, message: "no SHA256 for #{distro["Name"]}"
        end

        Entry.new(distro["Name"], source["Url"], sha256)
      end

      def names
        distros.map { |d| d["Name"] }
      end

      private

      def distros
        @flavors.values.flatten
      end

      def flavor_default(name)
        _, list = @flavors.find { |flavor, _| flavor.casecmp?(name) }
        list&.find { |d| d["Default"] }
      end
    end
  end
end
