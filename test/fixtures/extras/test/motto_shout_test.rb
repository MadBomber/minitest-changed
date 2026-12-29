# frozen_string_literal: true

require_relative "test_helper"
require_relative "../lib/sample/motto"

class MottoShoutTest < Minitest::Test
  def test_shout
    assert_equal "FIRST LINE", Sample::Motto.shout
  end
end
