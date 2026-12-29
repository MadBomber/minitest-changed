# frozen_string_literal: true

module Minitest
  module Changed
    # Predicts each of the last N merges into a base branch with the current map, to
    # measure how much a selection would have saved and how often it falls back.
    # Boot-line checks use each merge's own line numbers, so the result is approximate.
    class Replay
      Row = Struct.new(:commit, :subject, :changed, :selected, :total, :everything, :reason, keyword_init: true) do
        def share = total.zero? ? 1.0 : selected.fdiv(total)
      end

      attr_reader :config, :map, :git

      def initialize(config:, map:, git:)
        @config = config
        @map = map
        @git = git
      end

      def rows(base:, count:, merges_only: true)
        args = ["log", "--first-parent", "--format=%H%x09%s", "-n", count.to_s]
        args << "--merges" if merges_only
        git.run(*args, base, "--").lines.map do |line|
          sha, subject = line.chomp.split("\t", 2)
          predict(sha, subject.to_s)
        end
      end

      def predict(sha, subject)
        parent = "#{sha}^1"
        changes = Diff.new(git).changes(from: parent, to: sha)
        prediction = Predictor.new(
          config: config, map: map, changes: changes,
          sources: Predictor::Sources.new(git, from: parent, to: sha)
        ).predict
        Row.new(
          commit: sha[0, 12], subject: subject, changed: changes.size,
          selected: prediction.files.size, total: prediction.all_tests.size,
          everything: prediction.everything?, reason: prediction.everything_reasons.first
        )
      rescue Error => e
        Row.new(commit: sha[0, 12], subject: subject, changed: 0, selected: 0, total: 0, everything: true, reason: e.message)
      end

      def self.summary(rows)
        return { "commits" => 0 } if rows.empty?

        shares = rows.map(&:share).sort
        mid = shares.size / 2
        median = shares.size.odd? ? shares[mid] : (shares[mid - 1] + shares[mid]) / 2.0
        fallbacks = rows.count(&:everything)
        {
          "commits" => rows.size,
          "median_share" => median.round(3),
          "fallbacks" => fallbacks,
          "fallback_rate" => fallbacks.fdiv(rows.size).round(3)
        }
      end
    end
  end
end
