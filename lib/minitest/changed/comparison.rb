# frozen_string_literal: true

module Minitest
  module Changed
    # The test files that failed in a full run, set against a prediction.
    # A failing file the prediction did not select is an escape.
    class Comparison
      attr_reader :prediction, :failures

      def initialize(prediction, failures)
        @prediction = prediction
        @failures = failures
      end

      # Nothing escapes a prediction that selects everything.
      def escapes = prediction.everything? ? [] : failures - prediction.files

      def report
        lines = [
          "selected: #{prediction.summary}",
          "failing:  #{Changed.plural(failures.size, "test file")}",
          *failures.map { |file| "  #{mark(file)} #{file}" },
          "escapes:  #{escapes.size}"
        ]
        "#{lines.join("\n")}\n"
      end

      def mark(file) = escapes.include?(file) ? "ESCAPE  " : "selected"
    end
  end
end
