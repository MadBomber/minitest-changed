# frozen_string_literal: true

module Sample
  class Inventory
    def initialize
      @items = {}
    end

    def add(name, quantity, price)
      @items[name] = [quantity, price]
      self
    end

    def total
      @items.values.sum { |quantity, price| Calculator.new.multiply(quantity, price) }
    end

    def report
      require_relative "report"
      Report.new(self).to_s
    end
  end
end
