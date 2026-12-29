# frozen_string_literal: true

module Sample
  # Loaded by the first test that names it.
  module Late
    MOST = 5

    def self.one
      1
    end
  end
end
