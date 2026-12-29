# frozen_string_literal: true

require_relative "test_helper"
require_relative "../lib/sample/motto"

# Reads the constants and runs none of the file's methods.
class MottoTextTest < Minitest::Test
  def test_last_line
    assert_equal "second line", Sample::Motto::TEXT.lines.last.strip
  end

  def test_high
    assert_equal 9, Sample::Motto::LIMITS.fetch(:high)
  end
end
