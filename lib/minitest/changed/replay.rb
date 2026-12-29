# frozen_string_literal: true

require "json"

module Minitest
  module Changed
    # Predicts each of the last N merges into a base branch with the current map, to
    # measure how much a selection would have saved and how often it falls back.
    # Boot-line checks use each merge's own line numbers, so the result is approximate.
    class Replay
      # One replayed commit: how many files it changed and what the map selects for it.
      Row = Struct.new(:commit, :subject, :changed, :selected, :total, :everything, :reason, keyword_init: true) do
        # A row for a commit nothing is known about yet; it counts as a fallback until filled.
        def self.for(sha, subject)
          new(commit: sha[0, 12], subject: subject.to_s, changed: 0, selected: 0, total: 0, everything: true)
        end

        def fill(changed, prediction)
          self.changed = changed
          self.selected = prediction.files.size
          self.total = prediction.all_tests.size
          self.everything = prediction.everything?
          self.reason = prediction.everything_reasons.first
          self
        end

        def share = total.zero? ? 1.0 : selected.fdiv(total)

        def selection = everything ? "everything (#{reason})" : "#{selected}/#{total}"

        # One line of `replay`'s text output.
        def line
          format("%<commit>s %<changed>4d changed  %<selection>-40s %<subject>s",
                 commit: commit, changed: changed, selection: selection, subject: subject[0, 50])
        end
      end

      # Arguments for `git log` that choose which commits are replayed.
      MERGES = ["--merges"].freeze
      EVERY_COMMIT = [].freeze

      attr_reader :config, :map, :git

      def initialize(config:, map:, git:)
        @config = config
        @map = map
        @git = git
      end

      def rows(base:, count:, filter: MERGES)
        log = git.run("log", "--first-parent", "--format=%H%x09%s", "-n", count.to_s, *filter, base, "--")
        log.lines.map { |line| predict(*line.chomp.split("\t", 2)) }
      end

      def predict(sha, subject = "")
        row = Row.for(sha, subject)
        parent = git.parent(sha)
        changes = Diff.new(git).changes(from: parent, to: sha)
        sources = Predictor::Sources.new(git, from: parent, to: sha)
        row.fill(changes.size, Predictor.new(config: config, map: map, changes: changes, sources: sources).predict)
      rescue Error => e
        row.tap { row.reason = e.message }
      end

      def self.summary(rows)
        count = rows.size
        return { "commits" => 0 } if count.zero?

        fallbacks = rows.count(&:everything)
        {
          "commits" => count,
          "median_share" => median(rows.map(&:share)).round(3),
          "fallbacks" => fallbacks,
          "fallback_rate" => fallbacks.fdiv(count).round(3)
        }
      end

      def self.json(rows) = JSON.pretty_generate("rows" => rows.map(&:to_h), "summary" => summary(rows))

      def self.text(rows)
        [*rows.map(&:line), summary(rows).map { |key, value| "#{key}: #{value}" }.join("  ")].join("\n")
      end

      def self.median(values)
        sorted = values.sort
        size = sorted.size
        middle = sorted[size / 2]
        size.odd? ? middle : (sorted[(size / 2) - 1] + middle) / 2.0
      end
    end
  end
end
