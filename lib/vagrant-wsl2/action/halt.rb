# frozen_string_literal: true

module VagrantPlugins
  module Wsl2
    module Action
      class Halt
        def initialize(app, _env)
          @app = app
        end

        def call(env)
          env[:ui].info(I18n.t("vagrant_wsl2.halting"))
          env[:machine].provider.driver.halt
          @app.call(env)
        end
      end
    end
  end
end
