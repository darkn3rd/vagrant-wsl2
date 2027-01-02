# frozen_string_literal: true

require_relative "../wsl"

module VagrantPlugins
  module Wsl2
    module Action
      # Warns once per `vagrant up` when WSL is older than the version that the
      # plugin was last tested with.
      class WarnVersion
        @checked = false
        class << self
          attr_accessor :checked
        end

        def initialize(app, _env, wsl: Wsl)
          @app = app
          @wsl = wsl
        end

        def call(env)
          warn_if_old(env[:ui]) unless self.class.checked
          self.class.checked = true
          @app.call(env)
        end

        private

        def warn_if_old(ui)
          version = Wsl.version(@wsl.run("--version").stdout)
          return if version.nil? || version >= Gem::Version.new(Wsl::TESTED)

          ui.warn(I18n.t("vagrant_wsl2.wsl_old", version: version, tested: Wsl::TESTED))
        end
      end
    end
  end
end
