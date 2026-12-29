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

        def path = change.path

        # The reason, with the file it is about.
        def label = "#{path}: #{reason}"

        # "everything", "nothing" or "2 test files".
        def result
          case outcome
          when :everything then "everything"
          when :none then "nothing"
          else Changed.plural(tests.size, "test file")
          end
        end

        # One line of `predict --format explain`.
        def line = "  #{change.status.to_s[0].upcase} #{path} -> #{result}: #{reason}"
      end

      # The formats of `predict --format`, and the method that renders each.
      FORMATS = { "files" => :file_list, "explain" => :explain, "json" => :json_text }.freeze

      attr_reader :all_tests, :context, :decisions, :everything_reasons, :reasons, :warnings

      def self.everything(all_tests, reason, context: {})
        new(all_tests: all_tests, context: context).tap { |prediction| prediction.select_everything(reason) }
      end

      def initialize(all_tests:, context: {}, warnings: [])
        @all_tests = all_tests
        @context = context
        @warnings = warnings
        @decisions = []
        @everything_reasons = []
        @reasons = Hash.new { |hash, test| hash[test] = [] }
      end

      def everything? = everything_reasons.any?

      def select_everything(reason)
        everything_reasons << reason
      end

      def select(test, reason)
        list = reasons[test]
        list << reason unless list.include?(reason)
      end

      # Records a decision and selects what it selects.
      def add(decision)
        decisions << decision
        label = decision.label
        select_everything(label) if decision.outcome == :everything
        decision.tests.each { |test| select(test, label) }
      end

      def files = everything? ? all_tests : reasons.keys.sort

      # "everything" or "2 of 5 test files".
      def summary = everything? ? "everything" : "#{files.size} of #{all_tests.size} test files"

      # The summary with, for a fallback, the first reason for it.
      def headline = everything? ? "everything (#{everything_reasons.first})" : summary

      # The prediction as text in one of FORMATS, ending in a newline unless empty.
      def render(format) = public_send(FORMATS.fetch(format))

      def file_list = files.map { |file| "#{file}\n" }.join

      def json_text = "#{to_json}\n"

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
        blocks = [header_lines, decisions.map(&:line)].reject(&:empty?).flat_map { |block| block + [""] }
        "#{(blocks + selection_lines).join("\n")}\n"
      end

      # The context (map, base, number of changed files) and the warnings.
      def header_lines
        context.map { |key, value| "#{"#{key}:".ljust(8)} #{value}" } + warnings.map { |warning| "warning: #{warning}" }
      end

      # What was selected, with the reason for each line.
      def selection_lines
        if everything?
          ["selected everything (#{all_tests.size} test files):", *everything_reasons.map { |reason| "  #{reason}" }]
        else
          ["selected #{summary}:", *files.map { |file| "  #{file}  (#{reasons[file].join("; ")})" }]
        end
      end
    end
  end
end
