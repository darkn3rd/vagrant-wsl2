# frozen_string_literal: true

# The unit tests run on plain Ruby, without Vagrant. These stand-ins cover
# the little of Vagrant and log4r that the tested files use, and are only
# defined when the real ones aren't loaded.

unless defined?(Vagrant::Errors::VagrantError)
  module Vagrant
    module Errors
      class VagrantError < StandardError
        def self.error_namespace(namespace = nil)
          @namespace = namespace if namespace
          @namespace
        end

        def self.error_key(key = nil)
          @key = key if key
          @key
        end

        attr_reader :extra_data

        def initialize(extra_data = {})
          @extra_data = extra_data
          super("#{self.class.error_key}: #{extra_data.map { |k, v| "#{k}=#{v}" }.join(" ")}")
        end
      end

      class VMNotCreatedError < VagrantError; end
      class VMNotRunningError < VagrantError; end
    end
  end
end

unless Vagrant.respond_to?(:plugin)
  module Vagrant
    class FakeConfig
      UNSET_VALUE = Object.new

      def _detected_errors = []
    end

    def self.plugin(_version, _component) = FakeConfig
  end
end

begin
  require "log4r"
rescue LoadError
  nil
end

unless defined?(Log4r::Logger)
  module Log4r
    class Logger
      def initialize(_name); end

      %i[debug info warn error].each { |level| define_method(level) { |*| nil } }
    end
  end
end
  # The driver does `require "log4r"`; the stand-in above satisfies it.
  $LOADED_FEATURES << "log4r.rb"


begin
  require "vagrant/util/is_port_open"
rescue LoadError
  $LOADED_FEATURES << "vagrant/util/is_port_open.rb"
end

unless defined?(I18n)
  module I18n
    def self.t(key, **values) = "#{key} #{values}"
  end
end
