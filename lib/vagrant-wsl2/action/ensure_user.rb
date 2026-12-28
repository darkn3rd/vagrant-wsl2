# frozen_string_literal: true

module VagrantPlugins
  module Wsl2
    module Action
      # Creates the user when `config.ssh.username` changed after the import.
      class EnsureUser
        def initialize(app, _env)
          @app = app
        end

        def call(env)
          provider = env[:machine].provider
          provider.driver.ensure_user(provider.username)
          @app.call(env)
        end
      end
    end
  end
end
