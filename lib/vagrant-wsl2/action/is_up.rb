# frozen_string_literal: true

module VagrantPlugins
  module Wsl2
    module Action
      # Whether `vagrant up` has nothing left to do. A distro that is running
      # because someone opened a terminal in it hasn't got its synced folders
      # and would stop when that closes, so it still has to be started.
      class IsUp
        def initialize(app, _env)
          @app = app
        end

        def call(env)
          env[:result] = env[:machine].provider.driver.kept_running?
          @app.call(env)
        end
      end
    end
  end
end
