# frozen_string_literal: true

require_relative "../test_helper"

class ReopenedTest < Minitest::Test
  def test_second
    assert_equal "Ada", Sample::Formatter.title("ada")
  end
end
