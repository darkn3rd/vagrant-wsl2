# frozen_string_literal: true

require "test_helper"
require "rbconfig"
require "vagrant-wsl2/wsl"

class WslTest < Minitest::Test
  Wsl = VagrantPlugins::Wsl2::Wsl

  def ruby(code, **options, &block)
    Wsl.capture([{}, RbConfig.ruby, "-e", code], **options, &block)
  end

  def test_status_stdin_and_separate_streams
    seen = []
    result = ruby("print STDIN.read; warn 'bad'; exit 3", stdin: "in") { |type, text| seen << [type, text.strip] }
    assert_equal [3, "in", "bad"], [result.status, result.stdout, result.stderr.strip]
    assert_equal [%i[stderr bad], %i[stdout in]].map { |t, s| [t, s.to_s] }, seen.sort
  end

  def test_command_that_ignores_its_input
    assert_equal 0, ruby("exit 0", stdin: "x" * 1_000_000).status
  end

  def test_a_character_split_between_reads
    code = 'STDOUT.binmode; STDOUT.sync = true; "\u00e9\u20ac\u{1f600}".b.each_char { |c| print c; sleep 0.02 }'
    pieces = []
    ruby(code) { |_, text| pieces << text }
    assert_equal "é€😀", pieces.join
    assert pieces.all?(&:valid_encoding?)
  end

  def test_incomplete_tail
    assert_equal 0, Wsl.incomplete_tail("aé".b)
    assert_equal 1, Wsl.incomplete_tail("a\xC3".b)
    assert_equal 3, Wsl.incomplete_tail("\xF0\x9F\x98".b)
    assert_equal 0, Wsl.incomplete_tail("\x80\x80\x80\x80".b)
    assert_equal 0, Wsl.incomplete_tail("".b)
  end
end
