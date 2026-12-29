# frozen_string_literal: true

require_relative "test_helper"

class VersionTest < Minitest::Test
  def test_version
    assert_equal "1.0.0", Sample::VERSION
  end
end
