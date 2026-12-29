# frozen_string_literal: true

module Sample
  # Loaded only when a report is asked for.
  class Report
    def initialize(inventory)
      @inventory = inventory
    end

    def to_s
      "Total: #{@inventory.total}"
    end
  end
end
