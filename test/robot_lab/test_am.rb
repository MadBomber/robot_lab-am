# frozen_string_literal: true

require "test_helper"

class RobotLab::TestAm < Minitest::Test
  def test_that_it_has_a_version_number
    refute_nil ::RobotLab::Am::VERSION
  end

  def test_report_prints_even_when_warnings_are_off
    verbose = $VERBOSE
    $VERBOSE = nil
    _, err = capture_io { RobotLab::Am.report("daemon not running") }
    assert_equal "daemon not running\n", err
  ensure
    $VERBOSE = verbose
  end
end
