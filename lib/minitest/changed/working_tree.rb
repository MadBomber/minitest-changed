# frozen_string_literal: true

module Minitest
  module Changed
    # The prediction for a project's working tree against its map. When the map
    # cannot be trusted, the prediction selects everything and says why.
    class WorkingTree
      attr_reader :config, :git, :map

      def initialize(config, git: Git.new(config.root), map: Map.load(config.map_path))
        @config = config
        @git = git
        @map = map
      end

      def predict(base: nil)
        reason = distrust
        return Prediction.everything(config.test_files, reason) if reason

        base = base_commit(base)
        commit = map.commit
        changes = Diff.new(git).for_prediction(map_commit: commit, base: base)
        Predictor.new(config: config, map: map, changes: changes, sources: Predictor::Sources.new(git, from: commit))
                 .predict(context: context(base || "none", changes), warnings: warnings)
      end

      # Why the map cannot be used, or nil when it can.
      def distrust
        return "no map at #{map_name}; record one with `minitest-changed record`" unless map

        commit = map.commit
        return "the map names no commit" unless commit
        return "#{config.root} is not a git repository" unless git.repository?

        "the map's commit #{map.short_commit} is not in this repository" unless git.commit?(commit)
      end

      # The first of: the branch asked for, base_branch, git's default. nil when git has no such commit.
      def base_commit(requested)
        candidate = [requested, config.base_branch, git.default_base].compact.first
        candidate if candidate && git.commit?(candidate)
      end

      def warnings
        age = map.age_days
        limit = config.max_map_age_days
        return [] unless age && age > limit

        ["the map is #{age.round} days old (max_map_age_days: #{limit}); record a new one"]
      end

      # What `predict --format explain` prints above the decisions.
      def context(base_label, changes)
        { "map" => map_label, "base" => base_label, "changed" => Changed.plural(changes.size, "file") }
      end

      def map_label
        age = map.age_days
        "#{map_name} (commit #{map.short_commit}#{format(", %.1f days old", age) if age})"
      end

      def map_name = Changed.relative(config.map_path, config.root)
    end
  end
end
