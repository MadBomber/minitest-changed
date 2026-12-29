# frozen_string_literal: true

require_relative "../test_helper"

# One class written in two test files. Each file's tests belong to that file.
class ReopenedTest < Minitest::Test
  def test_first
    assert_equal 5, Sample::Calculator.new.add(2, 3)
  end
end
