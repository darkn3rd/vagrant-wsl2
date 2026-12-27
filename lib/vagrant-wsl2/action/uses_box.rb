# frozen_string_literal: true

module VagrantPlugins
  module Wsl2
    module Action
      class UsesBox
        def initialize(app, _env)
          @app = app
        end

        def call(env)
          env[:result] = env[:machine].provider_config.box?
          @app.call(env)
        end
      end
    end
  end
end
