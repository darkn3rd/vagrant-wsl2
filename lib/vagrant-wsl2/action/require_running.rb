# frozen_string_literal: true

module VagrantPlugins
  module Wsl2
    module Action
      # For `vagrant ssh`. An error, not just a message: the exit status of
      # `vagrant ssh -c` would otherwise say that the command succeeded.
      class RequireRunning
        def initialize(app, _env)
          @app = app
        end

        def call(env)
          state = env[:machine].state.id
          raise Vagrant::Errors::VMNotCreatedError if state == :not_created
          raise Vagrant::Errors::VMNotRunningError if state != :running

          @app.call(env)
        end
      end
    end
  end
end
