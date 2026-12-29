# frozen_string_literal: true

require "forwardable"

module Minitest
  module Changed
    # Records, for each test file, the project files its tests executed, and the lines run at boot.
    # Active only when MINITEST_CHANGED_RECORD names a directory.
    class Recorder
      extend Forwardable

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

      # What one process has recorded so far. A forked worker starts a new one.
      State = Struct.new(:pid, :tests, :counts, :boot, :runs, :error, :written) do
        def self.fresh = new(Process.pid, Hash.new { |hash, file| hash[file] = Set.new }, Hash.new(0), nil, 0, nil, false)

        # True in a forked worker, which inherits its parent's state.
        def stale? = pid != Process.pid

        def empty? = runs.zero? && error.nil?

        # One more test ran, in the given test file.
        def count_run(file)
          counts[file] += 1
          self.runs += 1
        end
      end

      attr_reader :config, :dir, :coverage

      def_delegators :@state, :tests, :counts, :boot, :runs, :error

      # The strategy that reads Ruby's line coverage for the project's own files.
      def self.coverage_for(config)
        Strategies::Coverage.new(root: config.root, exclude: config.method(:record_excluded?))
      end

      def initialize(config:, dir:, coverage: Recorder.coverage_for(config))
        root = config.root
        @config = config
        @dir = File.expand_path(dir, root)
        @paths = Paths.new(root)
        @coverage = coverage
        @mutex = Mutex.new
        @state = State.fresh
      end

      def start = coverage.start

      def around(test, &)
        forked if @state.stale?
        # A test run inside a test, in the same thread. What it executes counts for the
        # outer test, which is the one a selection has to run.
        return yield if @mutex.owned?
        return fail_with(parallel_message(test), &) unless @mutex.try_lock

        begin
          record(test, &)
        ensure
          @mutex.unlock
        end
      end

      def to_h
        {
          "metadata" => metadata,
          "boot" => boot || {},
          "tests" => tests.transform_values { |files| files.to_a.sort }.sort.to_h,
          "runs" => counts.sort.to_h,
          "error" => error
        }.compact
      end

      def write
        return if @state.written || @state.empty?

        @state.written = true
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

      # The test file a test belongs to. A method the test's own class defines belongs to the
      # file it is written in. An inherited one (from a base class or a module of shared tests)
      # belongs to the file of the class that runs it, since that is the file a selection must
      # run. Of the two files, one that is a test file is preferred.
      def test_file_for(test)
        method = test.method(test.name) rescue nil
        method_file = method&.source_location&.first
        files = [method_file, class_location(test.class)]
        files.reverse! unless method&.owner == test.class
        candidates = files.compact.filter_map { |path| @paths.relative(path) }
        candidates.find { |path| config.test_file?(path) } || candidates.first || method_file || "unknown"
      end

      private

      # Runs the test between two coverage snapshots and notes the files whose counts grew.
      def record(test)
        return yield if error

        before = snapshot
        return yield unless before

        @state.boot ||= boot_lines(before)
        result = yield
        after = snapshot
        note(test, before, after) if after
        result
      end

      # The lines that ran before the first test, test files left out.
      def boot_lines(counts)
        Strategies::Coverage.executed_lines(counts).reject { |file, _lines| config.test_file?(file) }
      end

      def note(test, before, after)
        file = test_file_for(test)
        tests[file].merge(Strategies::Coverage.touched(before, after) - [file])
        @state.count_run(file)
      end

      # The first failure stops recording for the rest of the run, so the message names
      # the test it was seen in.
      def parallel_message(test)
        klass = test.class
        "#{PARALLEL_MESSAGE} Seen in #{klass.name || klass}##{test.name}."
      end

      def snapshot
        coverage.snapshot
      rescue Error => e
        fail_with(e.message) { nil }
      end

      # Notes the first failure, says it once, and lets the test run unrecorded.
      def fail_with(message)
        unless error
          @state.error = message
          $stderr.puts "minitest-changed: #{message}"
        end
        yield
      end

      # A forked worker starts its own record and writes it when it exits.
      def forked
        @state = State.fresh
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
