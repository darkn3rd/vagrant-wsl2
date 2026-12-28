# frozen_string_literal: true

require "digest"
require "fileutils"
require "securerandom"

require "vagrant/util/downloader"
require "vagrant/util/platform"

require_relative "../catalog"

module VagrantPlugins
  module Wsl2
    module Action
      # Creates the distro from the box, the catalog or an image file.
      class Import
        BOX_IMAGE = "box.wsl"

        def self.install_dir(machine)
          dir = machine.provider_config.install_dir
          dir ? File.expand_path(dir, machine.env.root_path) : machine.data_dir.join("distro").to_s
        end

        def initialize(app, _env)
          @app = app
        end

        def call(env)
          machine = env[:machine]
          driver = machine.provider.driver
          raise Errors::WslTooOld unless driver.current_wsl?

          name = distro_name(machine, driver)
          with_image(env) do |image|
            env[:ui].info(I18n.t("vagrant_wsl2.importing", name: name))
            dir = self.class.install_dir(machine)
            FileUtils.mkdir_p(dir)
            machine.id = driver.import(name, dir, image)
          end
          set_up(machine)

          @app.call(env)
        end

        private

        # Leaves nothing half-made: the next `vagrant up` starts over. If the
        # distro can't be removed, the machine keeps its id, so that `vagrant
        # destroy` can: clearing it would delete the folder with the disk.
        def set_up(machine)
          machine.provider.driver.ensure_user(machine.provider.username)
        rescue StandardError
          remove(machine)
          raise
        end

        def remove(machine)
          machine.provider.driver.destroy
          machine.id = nil
        rescue StandardError => e
          machine.ui.warn(I18n.t("vagrant_wsl2.not_removed", message: e.message))
        end

        def distro_name(machine, driver)
          wanted = machine.provider_config.name
          if wanted
            raise Errors::NameTaken, name: wanted if driver.name_taken?(wanted)

            return wanted
          end

          base = "#{machine.env.root_path.basename}-#{machine.name}"
          base = base.gsub(/[^a-zA-Z0-9._-]+/, "-").sub(/\A[^a-zA-Z0-9]+/, "")
          name = base
          name = "#{base}-#{SecureRandom.hex(3)}" while driver.name_taken?(name)
          name
        end

        # Yields the path of the image to import.
        def with_image(env, &block)
          config = env[:machine].provider_config
          if config.distro
            entry = catalog_entry(env, config)
            env[:ui].detail(I18n.t("vagrant_wsl2.from_catalog", name: entry.name, url: entry.url))
            yield cached(env, entry.url, entry.sha256)
          elsif config.image
            from_file(env, config, &block)
          else
            yield box_image(env[:machine])
          end
        end

        def box_image(machine)
          raise Errors::NoSource unless machine.box

          path = machine.box.directory.join(BOX_IMAGE)
          raise Errors::BoxImageNotFound, name: machine.box.name, path: path unless path.file?

          path.to_s
        end

        def from_file(env, config)
          checksum = config.image_checksum&.downcase
          if config.image.match?(%r{\A(https?|file)://}i)
            return yield(cached(env, config.image, checksum)) if checksum

            in_temp(env) do |path|
              download(env, config.image, path)
              yield path
            end
          else
            path = File.expand_path(config.image, env[:machine].env.root_path)
            raise Errors::ImageNotFound, path: path unless File.file?(path)

            verify(path, checksum) if checksum
            yield path
          end
        end

        def catalog_entry(env, config)
          arch = env[:machine].config.vm.box_architecture
          arch = Vagrant::Util::Platform.architecture if arch.nil? || arch == :auto
          in_temp(env) do |path|
            Vagrant::Util::Downloader.new(config.catalog_url, path).download!
            Catalog.new(File.read(path, encoding: "bom|utf-8"), url: config.catalog_url)
                   .find(config.distro, arch.to_s)
          end
        end

        # Images are kept in ~/.vagrant.d/wsl2 under their SHA256, so machines
        # from the same image share one download.
        def cached(env, url, sha256)
          path = cache_dir(env).join("#{sha256}.wsl").to_s
          return path if File.file?(path)

          in_temp(env) do |part|
            download(env, url, part, sha256: sha256)
            FileUtils.mv(part, path)
          end
          path
        end

        def download(env, url, path, **checksum)
          env[:ui].info(I18n.t("vagrant_wsl2.downloading", url: url))
          Vagrant::Util::Downloader.new(url, path, ui: env[:ui], **checksum).download!
        ensure
          env[:ui].clear_line
        end

        def verify(path, expected)
          actual = Digest::SHA256.file(path).hexdigest
          return if actual == expected

          raise Vagrant::Errors::DownloaderChecksumError,
                source: path, path: path, type: "sha256", expected_checksum: expected, actual_checksum: actual
        end

        def in_temp(env)
          path = cache_dir(env).join("#{SecureRandom.hex(8)}.part").to_s
          yield path
        ensure
          FileUtils.rm_f(path)
        end

        def cache_dir(env)
          env[:machine].env.home_path.join("wsl2").tap(&:mkpath)
        end
      end
    end
  end
end
