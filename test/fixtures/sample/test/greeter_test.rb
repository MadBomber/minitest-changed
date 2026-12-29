# frozen_string_literal: true

require_relative "test_helper"

class GreeterTest < Minitest::Test
  def test_greet
    assert_equal "Hello, Grace Hopper!", Sample::Greeter.new.greet("grace hopper")
  end
end
