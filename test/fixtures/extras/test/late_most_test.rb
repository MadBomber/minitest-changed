# frozen_string_literal: true

require_relative "test_helper"
Sample.autoload(:Late, File.expand_path("../lib/sample/late.rb", __dir__))

# Reads a constant of the autoloaded file and runs none of its methods.
class LateMostTest < Minitest::Test
  def test_most
    assert_equal 5, Sample::Late::MOST
  end
end
