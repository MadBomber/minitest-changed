# frozen_string_literal: true

require "set"

module Minitest
  module Changed
    # Records, for each test file, the project files its tests executed, and the lines run at boot.
    # Active only when MINITEST_CHANGED_RECORD names a directory.
    class Recorder
      ENV_KEY = "MINITEST_CHANGED_RECORD"

      PARALLEL_MESSAGE = "tests ran at the same time in threads; coverage is per process, so a " \
                         "thread-parallel run cannot be recorded. Record with MT_CPU=1 and without " \
                         "parallelize_me!, or use process-based parallel workers."

      # Prepended to Minitest::Test.
      module Hook
        def run
          recorder = Changed.recorder
          return super unless recorder

          recorder.around(self) { super }
        end
      end

      attr_reader :config, :dir, :coverage, :tests, :boot, :runs, :error

      def initialize(config:, dir:, coverage: nil)
        @config = config
        @dir = File.expand_path(dir, config.root)
        @paths = Paths.new(config.root)
        @coverage = coverage || Strategies::Coverage.new(root: config.root, exclude: ->(path) { config.record_excluded?(path) })
        @mutex = Mutex.new
        reset
      end

      def start = coverage.start

      def around(test)
        forked if Process.pid != @pid
        return fail_with(PARALLEL_MESSAGE) { yield } unless @mutex.try_lock

        begin
          record(test) { yield }
        ensure
          @mutex.unlock
        end
      end

      def to_h
        {
          "metadata" => metadata,
          "boot" => boot || {},
          "tests" => tests.transform_values { |files| files.to_a.sort }.sort.to_h,
          "error" => error
        }.compact
      end

      def write
        return if @written || (runs.zero? && error.nil?)

        @written = true
        Store.write_part(dir, to_h)
      end

      def metadata
        git = Git.new(config.root)
        commit = git.repository? ? (git.head rescue nil) : nil
        {
          "commit" => commit,
          "commit_time" => commit && git.commit_time(commit),
          "ruby" => RUBY_VERSION,
          "minitest" => Minitest::VERSION,
          "tests" => runs
        }
      end

      # The test file a test belongs to: where its method is defined, or where its class is.
      def test_file_for(test)
        method_file = (test.method(test.name).source_location&.first rescue nil)
        class_file = class_location(test.class)
        candidates = [method_file, class_file].compact.filter_map { |path| @paths.relative(path) }
        candidates.find { |path| config.test_file?(path) } || candidates.first || method_file || "unknown"
      end

      private

      def reset
        @pid = Process.pid
        @tests = Hash.new { |h, k| h[k] = Set.new }
        @boot = nil
        @runs = 0
        @error = nil
        @written = false
      end

      def record(test)
        return yield if error

        before = snapshot
        return yield unless before

        @boot ||= Strategies::Coverage.executed_lines(before).reject { |file, _| config.test_file?(file) }
        result = yield
        after = snapshot
        return result unless after

        file = test_file_for(test)
        @tests[file].merge(Strategies::Coverage.touched(before, after) - [file])
        @runs += 1
        result
      end

      def snapshot
        coverage.snapshot
      rescue Error => e
        fail_with(e.message) { nil }
      end

      def fail_with(message)
        unless @error
          @error = message
          $stderr.puts "minitest-changed: #{message}"
        end
        yield
      end

      # A forked worker starts its own record and writes it when it exits.
      def forked
        reset
        at_exit { write }
      end

      def class_location(klass)
        name = klass.name
        return nil unless name&.match?(/\A[A-Z]\w*(::[A-Z]\w*)*\z/)

        Object.const_source_location(name)&.first
      rescue NameError
        nil
      end
    end
  end
end
