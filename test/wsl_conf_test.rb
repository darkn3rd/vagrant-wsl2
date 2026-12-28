# frozen_string_literal: true

require "test_helper"
require "vagrant-wsl2/wsl_conf"

class WslConfTest < Minitest::Test
  WslConf = VagrantPlugins::Wsl2::WslConf

  def test_empty_file
    assert_equal "[boot]\nsystemd=true\n\n[user]\ndefault=vagrant\n",
                 WslConf.merge("", boot: { systemd: true }, user: { default: "vagrant" })
  end

  def test_changes_a_setting_and_keeps_the_rest
    text = "# note\n[boot]\nsystemd = false\n#systemd=x\n\n[user]\ndefault=gentoo\n"
    assert_equal "# note\n[boot]\nsystemd=true\n#systemd=x\n\n[user]\ndefault=gentoo\n",
                 WslConf.merge(text, "boot" => { "systemd" => true })
  end

  def test_adds_a_setting_at_the_end_of_its_section
    assert_equal "[boot]\nsystemd=true\ncommand=x\n\n[user]\ndefault=a\n",
                 WslConf.merge("[boot]\nsystemd=true\n\n[user]\ndefault=a\n", "boot" => { "command" => "x" })
  end

  def test_same_key_in_another_section_is_left_alone
    assert_equal "[a]\nk=1\n[b]\nk=3\n", WslConf.merge("[a]\nk=1\n[b]\nk=2\n", "b" => { "k" => 3 })
  end

  def test_nothing_to_change_returns_the_same_text
    text = "[Boot]\n  systemd = true\n"
    assert_equal text, WslConf.merge(text, "boot" => { "systemd" => true })
  end
end
