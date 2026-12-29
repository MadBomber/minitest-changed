# frozen_string_literal: true

require_relative "test_helper"

# A test of test support: it builds a small test class and runs it inside itself,
# in the same thread, to look at the result.
class NestedTest < Minitest::Test
  def test_runs_another_test_inside_itself
    inner = Class.new(Minitest::Test) do
      def test_inner
        assert_equal 6, Sample::Calculator.new.multiply(2, 3)
      end
    end
    Minitest::Runnable.runnables.delete(inner) # so the suite does not run it a second time

    assert_predicate inner.new(:test_inner).run, :passed?
  end
end
