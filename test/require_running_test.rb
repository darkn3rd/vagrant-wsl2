# frozen_string_literal: true

require "test_helper"
require "vagrant-wsl2/action/require_running"

class RequireRunningTest < Minitest::Test
  State = Struct.new(:id)
  Machine = Struct.new(:state)

  # Whether the next action ran.
  def continues?(state)
    ran = false
    action = VagrantPlugins::Wsl2::Action::RequireRunning.new(->(_) { ran = true }, {})
    action.call(machine: Machine.new(State.new(state)))
    ran
  end

  def test_only_a_running_machine_gets_a_session
    assert continues?(:running)
    assert_raises(Vagrant::Errors::VMNotCreatedError) { continues?(:not_created) }
    assert_raises(Vagrant::Errors::VMNotRunningError) { continues?(:stopped) }
  end
end
