# frozen_string_literal: true

require_relative "test_helper"

class FormatterTest < Minitest::Test
  def test_title
    assert_equal "Ada Lovelace", Sample::Formatter.title("ada lovelace")
  end
end
