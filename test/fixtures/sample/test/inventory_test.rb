# frozen_string_literal: true

require_relative "test_helper"

class InventoryTest < Minitest::Test
  def test_total
    assert_equal 13, Sample::Inventory.new.add("pen", 3, 1).add("book", 1, 10).total
  end

  def test_report
    assert_equal "Total: 6", Sample::Inventory.new.add("pen", 2, 3).report
  end
end
