# frozen_string_literal: true

require "minitest"
require_relative "changed/version"

# Minitest's own namespace; this file adds the plugin entry point to it.
module Minitest
  # Runs only the test files a change can affect. See README.md.
  module Changed
    # Anything the user can put right: a bad setting, a missing map, a failed git command.
    class Error < StandardError; end

    LATE_MESSAGE = "minitest-changed: coverage started after the project's code loaded, so the map " \
                   "will miss it. Require \"minitest/changed\" at the top of test/test_helper.rb."

    class << self
      attr_reader :recorder

      # Starts coverage and hooks Minitest::Test so each test's files are recorded into `dir`.
      # Yields :started or :existing, whichever Recorder#start returned. Returns the recorder.
      def start_recording(dir, config: Config.load)
        rec = Recorder.new(config: config, dir: dir)
        started = rec.start
        yield started if block_given?
        install(rec)
      end

      # Makes `rec` the recorder every test and every fork reports to, and has it write
      # when the run ends.
      def install(rec)
        @recorder = rec
        prepend_once(Minitest::Test, Recorder::Hook)
        prepend_once(Process.singleton_class, Recorder::ForkHook)
        Minitest.after_run { rec.write }
        rec
      end

      def prepend_once(target, hook)
        target.prepend(hook) unless target.ancestors.include?(hook)
      end

      # Called by Minitest through plugin_changed_init.
      def plugin_init(_options, env: ENV)
        return if @plugin_initialized

        @plugin_initialized = true
        failures = env.fetch(FailureLog::ENV_KEY, "")
        Minitest.reporter << FailureLog.new(failures) unless failures.empty?
        start_recording_late(env.fetch(Recorder::ENV_KEY, ""))
      end

      # Recording asked for, but the project never required "minitest/changed" early:
      # start now, and say that code loaded so far is missing from the map.
      def start_recording_late(dir)
        return if dir.empty? || recorder

        start_recording(dir) { |started| $stderr.puts LATE_MESSAGE if started == :started }
      end

      # The prediction for the working tree against the map, with the fallbacks
      # that select everything when the map cannot be trusted.
      def predict(config, base: nil) = WorkingTree.new(config).predict(base: base)

      def relative(path, root) = Paths.new(root).relative(path) || path

      # "1 file", "2 files".
      def plural(count, noun) = "#{count} #{noun}#{"s" unless count == 1}"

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
require_relative "changed/statements"
require_relative "changed/test_files"
require_relative "changed/recorder"
require_relative "changed/failure_log"
require_relative "changed/ruby_source"
require_relative "changed/prediction"
require_relative "changed/predictor"
require_relative "changed/working_tree"

Minitest::Changed.register_plugin

record_dir = ENV.fetch(Minitest::Changed::Recorder::ENV_KEY, "")
Minitest::Changed.start_recording(record_dir) unless record_dir.empty? || Minitest::Changed.recorder
