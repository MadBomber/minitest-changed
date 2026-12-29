# frozen_string_literal: true

require_relative "test_helper"
Sample.autoload(:Late, File.expand_path("../lib/sample/late.rb", __dir__))

class LateOneTest < Minitest::Test
  def test_one
    assert_equal 1, Sample::Late.one
  end
end
