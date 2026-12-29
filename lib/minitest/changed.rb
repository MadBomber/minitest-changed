# frozen_string_literal: true

require "minitest"
require_relative "changed/version"

module Minitest
  # Runs only the test files a change can affect. See README.md.
  module Changed
    class Error < StandardError; end

    class << self
      attr_accessor :recorder

      # Starts coverage and hooks Minitest::Test so each test's files are recorded into `dir`.
      def start_recording(dir, config: nil, late: false)
        return recorder if recorder

        config ||= Config.load
        rec = Recorder.new(config: config, dir: dir)
        if rec.start == :started && late
          $stderr.puts "minitest-changed: coverage started after the project's code loaded, so the map " \
               "will miss it. Require \"minitest/changed\" at the top of test/test_helper.rb."
        end
        self.recorder = rec
        Minitest::Test.prepend(Recorder::Hook) unless Minitest::Test.ancestors.include?(Recorder::Hook)
        Minitest.after_run { rec.write }
        rec
      end

      # Called by Minitest through plugin_changed_init.
      def plugin_init(_options)
        return if @plugin_initialized

        @plugin_initialized = true
        failures = ENV.fetch(FailureLog::ENV_KEY, "")
        Minitest.reporter << FailureLog.new(failures) unless failures.empty?
        record = ENV.fetch(Recorder::ENV_KEY, "")
        start_recording(record, late: true) unless record.empty?
      end

      # The prediction for the working tree against the map, with the fallbacks
      # that select everything when the map cannot be trusted.
      def predict(config, base: nil)
        git = Git.new(config.root)
        all = config.test_files
        map_name = relative(config.map_path, config.root)
        map = Map.load(config.map_path)

        return Prediction.everything(all, "no map at #{map_name}; record one with `minitest-changed record`") unless map
        return Prediction.everything(all, "the map names no commit") unless map.commit
        return Prediction.everything(all, "#{config.root} is not a git repository") unless git.repository?
        return Prediction.everything(all, "the map's commit #{map.commit[0, 12]} is not in this repository") unless git.commit?(map.commit)

        base ||= config.base_branch || git.default_base
        base = nil if base && !git.commit?(base)
        age = map.age_days
        warnings = []
        if age && age > config.max_map_age_days
          warnings << "the map is #{age.round} days old (max_map_age_days: #{config.max_map_age_days}); record a new one"
        end
        context = {
          "map" => "#{map_name} (commit #{map.commit[0, 12]}#{format(", %.1f days old", age) if age})",
          "base" => base || "none"
        }
        changes = Diff.new(git).for_prediction(map_commit: map.commit, base: base)
        context["changed"] = "#{changes.size} file#{"s" unless changes.size == 1}"
        Predictor.new(
          config: config, map: map, changes: changes,
          sources: Predictor::Sources.new(git, from: map.commit),
          context: context, warnings: warnings
        ).predict
      end

      def relative(path, root) = Paths.new(root).relative(path) || path

      # Minitest 5 finds minitest/changed_plugin.rb and registers it by itself; Minitest 6
      # loads no plugins by itself, so there the gem adds its own name. Returns the list.
      def register_plugin(extensions = Minitest.extensions, minitest_version: Minitest::VERSION)
        return extensions if minitest_version.to_i < 6 || extensions.include?("changed")

        extensions << "changed"
      end
    end
  end

  def self.plugin_changed_init(options) = Changed.plugin_init(options)
end

require_relative "changed/paths"
require_relative "changed/config"
require_relative "changed/git"
require_relative "changed/diff"
require_relative "changed/map"
require_relative "changed/store"
require_relative "changed/strategies/coverage"
require_relative "changed/recorder"
require_relative "changed/failure_log"
require_relative "changed/ruby_source"
require_relative "changed/prediction"
require_relative "changed/predictor"

Minitest::Changed.register_plugin

record_dir = ENV.fetch(Minitest::Changed::Recorder::ENV_KEY, "")
Minitest::Changed.start_recording(record_dir) unless record_dir.empty?
