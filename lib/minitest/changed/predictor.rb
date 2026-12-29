# frozen_string_literal: true

require "set"

module Minitest
  module Changed
    # Applies the prediction rules to a list of changes. For each changed file the first
    # matching rule decides; a change the map cannot explain selects everything.
    class Predictor
      # Old and new contents of a changed file, for the whitespace-and-comments rule.
      class Sources
        def initialize(git, from:, to: nil)
          @git = git
          @from = from
          @to = to
        end

        def old(change) = @git.show(@from, change.source_path)

        def new(change)
          return @git.show(@to, change.path) if @to

          path = File.join(@git.root, change.path)
          File.exist?(path) ? File.binread(path) : nil
        end
      end

      attr_reader :config, :map, :changes, :sources

      def initialize(config:, map:, changes:, sources:, context: {}, warnings: [])
        @config = config
        @map = map
        @changes = changes
        @sources = sources
        @context = context
        @warnings = warnings
        @all_tests = config.test_files
        @existing = @all_tests.to_set
      end

      def predict
        prediction = Prediction.new(all_tests: @all_tests, context: @context, warnings: @warnings)
        if changes.size > config.max_changed_files
          prediction.everything!("#{changes.size} files changed, more than max_changed_files (#{config.max_changed_files})")
        else
          changes.each { |change| decide(change, prediction) }
        end
        config.always_run_tests.each { |test| prediction.select(test, "always_run") }
        prediction
      end

      private

      def decide(change, prediction)
        outcome, tests, reason = rule_for(change)
        prediction.decide(change, outcome, tests: tests || [], reason: reason)
      end

      def rule_for(change)
        path = change.path
        return branch_rule(change) if change.scope == :base

        if [path, change.old_path].compact.any? { |p| config.full_suite?(p) }
          return [:everything, nil, "matches full_suite_on"]
        end

        if config.test_file?(path)
          return [:none, nil, "test file deleted"] if change.deleted?

          return [:tests, existing([path]), "test file #{change.status}"]
        end

        if change.modified? && path.end_with?(".rb") && RubySource.equivalent?(sources.old(change), sources.new(change))
          return [:none, nil, "only whitespace or comments changed"]
        end

        return [:everything, nil, "changes a line that ran at boot"] if boot_hit?(change)

        declared = config.declared_tests(path)
        users = existing(map.users(change.source_path) | map.users(path))
        if declared.any? || users.any?
          reason = [("declared rule" if declared.any?), (users_reason(change) if users.any?)].compact.join(" and ")
          return [:tests, (declared | users).sort, reason]
        end

        if change.added? || change.renamed?
          named = config.named_tests(path)
          return [:tests, named, "new file; naming rule"] if named.any?
        end

        return [:none, nil, "ran at boot, but no test ran the changed lines"] if map.booted?(change.source_path) && !change.deleted?
        return [:none, nil, "matches unmapped_ok"] if config.unmapped_ok?(path)

        [:everything, nil, "not in the map"]
      end

      # Changed on the branch, but as it was when the map was recorded.
      def branch_rule(change)
        path = change.path
        return [:tests, [path], "test file changed on the branch"] if config.test_file?(path) && @existing.include?(path)

        users = existing(map.users(change.source_path) | map.users(path))
        return [:tests, users, "changed on the branch; the tests used it"] if users.any?

        [:none, nil, "changed on the branch, unchanged since the map's commit"]
      end

      def boot_hit?(change)
        lines = map.boot[change.source_path]
        return false unless lines
        return true if change.old_lines.nil?

        change.old_lines.intersect?(lines)
      end

      def users_reason(change)
        change.deleted? ? "deleted; the tests used it" : "the tests used it"
      end

      def existing(tests) = tests.select { |test| @existing.include?(test) }.sort
    end
  end
end
