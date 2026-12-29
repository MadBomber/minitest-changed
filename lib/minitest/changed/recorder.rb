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

      # Prepended to Process's singleton class. Ruby empties the line counts of a forked
      # child, so the lines run so far are kept for the child before each fork.
      module ForkHook
        def _fork
          Changed.recorder&.before_fork
          super
        end
      end

      # What one process has recorded so far. A forked worker starts a new one.
      # `boot` is the lines run before the first test; `loads` the load-time lines of
      # the files a test loaded; `inherited` the lines a parent process ran before it
      # forked this one, and the lines this one hands down in turn.
      State = Struct.new(:pid, :tests, :counts, :boot, :loads, :inherited, :runs, :error, :written) do
        def self.fresh(inherited = {}) = new(Process.pid, sets, Hash.new(0), nil, sets, inherited, 0, nil, false)

        def self.sets = Hash.new { |hash, file| hash[file] = Set.new }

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

      def_delegators :@state, :tests, :counts, :boot, :loads, :runs, :error

      # The strategy that reads Ruby's line coverage for the project's own files.
      def self.coverage_for(config)
        Strategies::Coverage.new(root: config.root, exclude: config.method(:record_excluded?))
      end

      # Two { file => line numbers } records as one.
      def self.join(first, second) = first.merge(second) { |_file, lines, more| (lines | more).sort }

      def initialize(config:, dir:, coverage: Recorder.coverage_for(config))
        root = config.root
        @config = config
        @dir = File.expand_path(dir, root)
        @test_files = TestFiles.new(config)
        @coverage = coverage
        @mutex = Mutex.new
        @state = State.fresh
      end

      # Starts coverage and the watch on test classes. Returns :started or :existing,
      # whichever the coverage strategy did.
      def start
        @test_files.watch
        coverage.start
      end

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

      # Called in the parent before every fork: keeps the lines run so far, which the
      # child's coverage will no longer hold. A fork must not fail because of recording.
      def before_fork
        @state.inherited = boot_so_far
      rescue StandardError
        nil
      end

      # The lines run before this process's first test, or up to now when it has run
      # none, with the lines a parent process handed down.
      def boot_so_far
        return boot if boot && !@state.stale?

        inherited = @state.inherited
        counts = snapshot
        counts ? Recorder.join(inherited, boot_lines(counts)) : inherited
      end

      # The map's boot section: the lines run before the first test and the load-time
      # lines of the files a test loaded, each statement taken whole.
      def load_time_lines
        lines = Recorder.join(boot || {}, loads.transform_values(&:to_a))
        lines.to_h { |file, numbers| [file, whole_statements(file, numbers)] }
      end

      # The lines, with the other lines of every statement that is written on several.
      def whole_statements(file, lines)
        statements = statements_of(file)
        statements ? statements.complete(lines) : lines.sort
      end

      # The parse of a project file, or nil when it cannot be read as Ruby.
      def statements_of(file) = Statements.read(File.join(config.root, file))

      def to_h
        {
          "metadata" => metadata,
          "boot" => load_time_lines,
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

      # The test file a test belongs to; see TestFiles#for.
      def test_file_for(test) = @test_files.for(test)

      private

      # Runs the test between two coverage snapshots and notes the files whose counts grew.
      def record(test)
        return yield if error

        before = snapshot
        return yield unless before

        @state.boot ||= Recorder.join(@state.inherited, boot_lines(before))
        result = yield
        after = snapshot
        note(test, before, after) if after
        result
      end

      # The lines that ran before the first test, test files left out.
      def boot_lines(counts)
        Strategies::Coverage.executed_lines(counts).reject { |file, _lines| config.test_file?(file) }
      end

      # A file the test loaded is credited to the test only when the test ran more of
      # it than the load: which test loads a file is a matter of the order of the run.
      def note(test, before, after)
        file = test_file_for(test)
        touched = Strategies::Coverage.touched(before, after) - [file]
        used, loaded = touched.partition { |path| before.key?(path) || config.test_file?(path) }
        tests[file].merge(used, loaded.select { |path| note_load(path, after[path]) })
        @state.count_run(file)
      end

      # Keeps the load-time lines of a file a test loaded. True when the lines that ran
      # go beyond the load, into a method or a block. A file that cannot be read as
      # Ruby counts both ways.
      def note_load(path, counts)
        lines = Strategies::Coverage.line_numbers(counts)
        statements = statements_of(path)
        loads[path].merge(statements ? statements.load_lines(lines) : lines)
        statements.nil? || statements.later?(lines)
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

      # A forked worker starts its own record, from the lines its parent ran, and
      # writes it when it exits.
      def forked
        @state = State.fresh(@state.inherited)
        at_exit { write }
      end
    end
  end
end
