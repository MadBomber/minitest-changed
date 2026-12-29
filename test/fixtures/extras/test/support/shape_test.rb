# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/sample/shape"

# A shared base class in a file whose name matches the test glob. Its test method
# runs here once, and once more in every subclass, which live in other files.
class ShapeTest < Minitest::Test
  def sides = 3

  def test_describes_itself
    assert_equal "a shape with #{sides} sides", Sample::Shape.describe(sides)
  end
end
