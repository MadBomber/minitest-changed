# frozen_string_literal: true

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
          path = change.path
          return @git.show(@to, path) if @to

          file = File.join(@git.root, path)
          File.exist?(file) ? File.binread(file) : nil
        end
      end

      # The rules for a change since the map's commit, in the order they are tried.
      # Each returns [outcome, test files, reason], or nil when it does not apply.
      RULES = %i[full_suite_rule test_file_rule cosmetic_rule boot_rule used_rule naming_rule quiet_rule].freeze

      UNEXPLAINED = [:everything, [], "not in the map"].freeze

      attr_reader :config, :map, :changes, :sources

      def initialize(config:, map:, changes:, sources:)
        @config = config
        @map = map
        @changes = changes
        @sources = sources
        @all_tests = config.test_files
      end

      def predict(context: {}, warnings: [])
        prediction = Prediction.new(all_tests: @all_tests, context: context, warnings: warnings)
        reason = too_many
        if reason
          prediction.select_everything(reason)
        else
          changes.each { |change| prediction.add(decision_for(change)) }
        end
        config.always_run_tests.each { |test| prediction.select(test, "always_run") }
        prediction
      end

      # Why the changes are too many to look at one by one, or nil.
      def too_many
        count = changes.size
        limit = config.max_changed_files
        "#{count} files changed, more than max_changed_files (#{limit})" if count > limit
      end

      def decision_for(change)
        outcome, tests, reason = rule_for(change)
        Prediction::Decision.new(change: change, outcome: outcome, tests: tests, reason: reason)
      end

      # [outcome, test files, reason] from the first rule that applies.
      def rule_for(change)
        return branch_rule(change) if change.scope == :base

        RULES.lazy.filter_map { |rule| send(rule, change) }.first || UNEXPLAINED
      end

      private

      def full_suite_rule(change)
        paths = [change.path, change.old_path].compact
        [:everything, [], "matches full_suite_on"] if paths.any? { |path| config.full_suite?(path) }
      end

      # A test file selects itself, and the test files that ran its code: a shared base
      # class or a module of shared tests is written in a test file too.
      def test_file_rule(change)
        path = change.path
        return unless config.test_file?(path)

        users = users_of(change)
        reason = "test file #{change.status}"
        return [:tests, (existing([path]) | users).sort, "#{reason}; other tests used it"] if users.any?

        change.deleted? ? [:none, [], reason] : [:tests, existing([path]), reason]
      end

      def cosmetic_rule(change)
        return unless change.modified? && change.path.end_with?(".rb")
        return unless RubySource.equivalent?(sources.old(change), sources.new(change))

        [:none, [], "only whitespace or comments changed"]
      end

      def boot_rule(change)
        lines = map.boot[change.source_path]
        [:everything, [], "changes a line that ran at boot"] if lines && change.touches?(lines)
      end

      # Tests a declared rule names, and tests the map says used the file.
      def used_rule(change)
        found = { "declared rule" => config.declared_tests(change.path), change.used_reason => users_of(change) }
        found = found.reject { |_reason, tests| tests.empty? }
        [:tests, found.values.flatten.uniq.sort, found.keys.join(" and ")] unless found.empty?
      end

      def naming_rule(change)
        return unless change.added? || change.renamed?

        named = config.named_tests(change.path)
        [:tests, named, "new file; naming rule"] if named.any?
      end

      # The two cases in which a file the rules above did not place selects nothing.
      def quiet_rule(change)
        if map.booted?(change.source_path) && !change.deleted?
          return [:none, [], "ran at boot, but no test ran the changed lines"]
        end

        [:none, [], "matches unmapped_ok"] if config.unmapped_ok?(change.path)
      end

      # Changed on the branch, but as it was when the map was recorded.
      def branch_rule(change)
        path = change.path
        users = users_of(change)
        if config.test_file?(path) && @all_tests.include?(path)
          return [:tests, ([path] | users).sort, "test file changed on the branch"]
        end
        return [:tests, users, "changed on the branch; the tests used it"] if users.any?

        [:none, [], "changed on the branch, unchanged since the map's commit"]
      end

      # Test files that still exist and that used the file, under its old or new name.
      def users_of(change) = existing(map.users(change.source_path) | map.users(change.path))

      def existing(tests) = (tests & @all_tests).sort
    end
  end
end
