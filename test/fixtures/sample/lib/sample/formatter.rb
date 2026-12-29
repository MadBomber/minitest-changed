# frozen_string_literal: true

module Sample
  module Formatter
    def self.title(text)
      text.split.map(&:capitalize).join(" ")
    end
  end
end
