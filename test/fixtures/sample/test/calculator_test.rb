# frozen_string_literal: true

require_relative "test_helper"

class CalculatorTest < Minitest::Test
  def test_add
    assert_equal 5, Sample::Calculator.new.add(2, 3)
  end

  def test_multiply
    assert_equal 6, Sample::Calculator.new.multiply(2, 3)
  end
end
