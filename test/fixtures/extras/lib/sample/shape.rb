# frozen_string_literal: true

module Sample
  module Shape
    def self.describe(sides)
      noun = sides == 1 ? "side" : "sides"
      "a shape with #{sides} #{noun}"
    end
  end
end
