# frozen_string_literal: true

require "json"

module Minitest
  module Changed
    # The test files a change selects, and why.
    class Prediction
      # One per changed file: the rule that matched, the tests it selected, and why.
      Decision = Struct.new(:change, :outcome, :tests, :reason, keyword_init: true) do
        def to_h
          { "change" => change.to_h, "outcome" => outcome.to_s, "tests" => tests, "reason" => reason }
        end
      end

      attr_reader :all_tests, :context, :decisions, :everything_reasons, :reasons, :warnings

      def self.everything(all_tests, reason, context: {})
        new(all_tests: all_tests, context: context).tap { |p| p.everything!(reason) }
      end

      def initialize(all_tests:, context: {}, warnings: [])
        @all_tests = all_tests
        @context = context
        @warnings = warnings
        @decisions = []
        @everything_reasons = []
        @reasons = Hash.new { |h, k| h[k] = [] }
      end

      def everything? = everything_reasons.any?

      def everything!(reason)
        everything_reasons << reason
      end

      def select(test, reason)
        reasons[test] << reason unless reasons[test].include?(reason)
      end

      def decide(change, outcome, tests: [], reason:)
        decisions << Decision.new(change: change, outcome: outcome, tests: tests, reason: reason)
        everything!("#{change.path}: #{reason}") if outcome == :everything
        tests.each { |test| select(test, "#{change.path}: #{reason}") }
      end

      def files = everything? ? all_tests : reasons.keys.sort

      def to_h
        {
          "everything" => everything?,
          "everything_reasons" => everything_reasons,
          "files" => files,
          "total" => all_tests.size,
          "reasons" => reasons.sort.to_h,
          "decisions" => decisions.map(&:to_h),
          "warnings" => warnings,
          "context" => context
        }
      end

      def to_json(*) = JSON.pretty_generate(to_h)

      def explain
        lines = []
        context.each { |key, value| lines << format("%-8s %s", "#{key}:", value) }
        warnings.each { |warning| lines << "warning: #{warning}" }
        lines << "" if lines.any?
        decisions.each do |d|
          result = case d.outcome
                   when :everything then "everything"
                   when :none then "nothing"
                   else "#{d.tests.size} test file#{"s" unless d.tests.size == 1}"
                   end
          lines << "  #{d.change.status.to_s[0].upcase} #{d.change.path} -> #{result}: #{d.reason}"
        end
        lines << "" if decisions.any?
        if everything?
          lines << "selected everything (#{all_tests.size} test files):"
          everything_reasons.each { |reason| lines << "  #{reason}" }
        else
          lines << "selected #{files.size} of #{all_tests.size} test files:"
          files.each { |file| lines << "  #{file}  (#{reasons[file].join("; ")})" }
        end
        "#{lines.join("\n")}\n"
      end
    end
  end
end
