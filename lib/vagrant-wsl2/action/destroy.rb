# frozen_string_literal: true

require "fileutils"

module VagrantPlugins
  module Wsl2
    module Action
      class Destroy
        def initialize(app, _env)
          @app = app
        end

        # wsl --unregister deletes the virtual disk; the folder it was in is
        # only removed when nothing else is there.
        def call(env)
          machine = env[:machine]
          env[:ui].info(I18n.t("vagrant_wsl2.destroying"))
          machine.provider.driver.destroy
          machine.id = nil
          remove_empty(Import.install_dir(machine))
          @app.call(env)
        end

        private

        def remove_empty(dir)
          FileUtils.rmdir(dir)
        rescue SystemCallError
          nil
        end
      end
    end
  end
end
