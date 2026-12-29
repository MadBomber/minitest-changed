# frozen_string_literal: true

module Sample
  # Constants written over several lines, and one method.
  module Motto
    TEXT = <<~WORDS
      first line
      second line
    WORDS

    LIMITS = {
      low: 1,
      high: 9
    }.freeze

    def self.shout
      TEXT.lines.first.strip.upcase
    end
  end
end
