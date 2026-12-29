# frozen_string_literal: true

require "json"

module Minitest
  module Changed
    # Predicts past commits of a base branch with the current map, to measure how much a
    # selection would have saved and how often it falls back to everything.
    # Boot-line checks use each commit's own line numbers, so the result is approximate.
    class Replay
      # One replayed commit: how many files it changed and what the map selects for it.
      # `selected` and `total` count test files; `selected_tests` and `total_tests` count
      # the tests those files ran when the map was recorded. For a fallback to everything,
      # `rule` is the rule that caused it and `file` the first file it was applied to.
      Row = Struct.new(
        :commit, :subject, :changed, :selected, :total, :everything, :reason,
        :file, :rule, :selected_tests, :total_tests, keyword_init: true
      ) do
        # A row for a commit nothing is known about yet; it counts as a fallback until filled.
        def self.for(sha, subject)
          new(commit: sha[0, 12], subject: subject.to_s, changed: 0, selected: 0, total: 0,
              everything: true, selected_tests: 0, total_tests: 0)
        end

        def fill(changed, prediction)
          self.changed = changed
          self.selected = prediction.files.size
          self.total = prediction.all_tests.size
          self.everything = prediction.everything?
          self.reason = prediction.everything_reasons.first
          blame(prediction.decisions.find { |decision| decision.outcome == :everything })
        end

        # Notes which rule fell back to everything, and for which file. With no decision
        # to blame, the reason is about the commit as a whole (too many changed files).
        def blame(decision)
          self.file = decision&.path
          self.rule = decision ? decision.reason : reason.to_s.sub(/\A\d+ files changed, /, "")
          self
        end

        # The commit could not be predicted. It stays a fallback to everything.
        def failed(message)
          self.reason = message
          self.rule = "could not be replayed"
          self
        end

        # Sets the share by tests: `runs` tests of the selected files, out of `total_runs`.
        def weigh(runs, total_runs)
          self.total_tests = total_runs
          self.selected_tests = everything ? total_runs : runs
          self
        end

        def share = total.zero? ? 1.0 : selected.fdiv(total)

        # nil when the map does not say how many tests each test file runs.
        def test_share
          tests = total_tests.to_i
          selected_tests.fdiv(tests) unless tests.zero?
        end

        def selection = everything ? "everything (#{reason})" : "#{selected}/#{total}"

        # One line of `replay`'s text output.
        def line
          format("%<commit>s %<changed>4d changed  %<selection>-40s %<subject>s",
                 commit: commit, changed: changed, selection: selection, subject: subject[0, 50])
        end
      end

      # Arguments for `git log` that choose which commits are replayed.
      MERGES = %w[--first-parent --merges].freeze
      EVERY_COMMIT = %w[--first-parent].freeze
      # The commits made on branches. They are not on the first-parent line of a base
      # branch that receives its work as merges.
      BRANCH_COMMITS = %w[--no-merges].freeze

      # Command-line options and the filter each asks for; the first one given wins.
      FILTERS = { 'branch-commits': BRANCH_COMMITS, 'all-commits': EVERY_COMMIT }.freeze

      attr_reader :config, :map, :git

      # The filter for a hash of command-line options; MERGES when none asks for another.
      def self.filter(options)
        FILTERS.each { |option, filter| return filter if options[option] }
        MERGES
      end

      def initialize(config:, map:, git:)
        @config = config
        @map = map
        @git = git
      end

      def rows(base:, count:, filter: MERGES)
        log = git.run("log", "--format=%H%x09%s", "-n", count.to_s, *filter, base, "--")
        log.lines.map { |line| predict(*line.chomp.split("\t", 2)) }
      end

      # The row for one commit, predicted against its first parent.
      def predict(sha, subject = "")
        row = Row.for(sha, subject)
        total_runs = map.total_runs
        parent = git.parent(sha)
        changes = Diff.new(git).changes(from: parent, to: sha)
        sources = Predictor::Sources.new(git, from: parent, to: sha)
        prediction = Predictor.new(config: config, map: map, changes: changes, sources: sources).predict
        row.fill(changes.size, prediction).weigh(map.runs_in(prediction.files), total_runs)
      rescue Error => e
        row.failed(e.message).weigh(0, total_runs)
      end

      def self.summary(rows)
        count = rows.size
        return { "commits" => 0 } if count.zero?

        fallbacks = rows.select(&:everything)
        {
          "commits" => count,
          "median_share" => median(rows.map(&:share)).round(3),
          "median_test_share" => median(rows.filter_map(&:test_share))&.round(3),
          "fallbacks" => fallbacks.size,
          "fallback_rate" => fallbacks.size.fdiv(count).round(3),
          "fallback_reasons" => tally(fallbacks.map(&:rule)),
          "fallback_files" => tally(fallbacks.filter_map(&:file))
        }.compact
      end

      # { value => how often it occurs }, most frequent first, ties in alphabetical order.
      def self.tally(values) = values.tally.sort_by { |value, count| [-count, value.to_s] }.to_h

      def self.json(rows) = JSON.pretty_generate("rows" => rows.map(&:to_h), "summary" => summary(rows))

      # The rows, then the numbers of the summary on one line, then its tallies.
      def self.text(rows)
        tallies, numbers = summary(rows).partition { |_key, value| value.is_a?(Hash) }
        lines = rows.map(&:line)
        lines << numbers.map { |key, value| "#{key}: #{value}" }.join("  ")
        lines.concat(tallies.flat_map { |key, counts| tally_lines(key, counts) })
        lines.join("\n")
      end

      def self.tally_lines(key, counts)
        return [] if counts.empty?

        ["#{key.tr("_", " ")}:", *counts.map { |value, count| format("  %<count>4d  %<value>s", count: count, value: value) }]
      end

      # nil for no values.
      def self.median(values)
        sorted = values.sort
        size = sorted.size
        return nil if size.zero?

        middle = sorted[size / 2]
        size.odd? ? middle : (sorted[(size / 2) - 1] + middle) / 2.0
      end
    end
  end
end
