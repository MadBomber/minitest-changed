# frozen_string_literal: true

require "optparse"
require "shellwords"
require "json"
require "tmpdir"
require_relative "../changed"
require_relative "comparison"
require_relative "replay"

module Minitest
  module Changed
    # minitest-changed COMMAND [options]
    class CLI
      COMMANDS = {
        "record" => "run the suite with recording on, then merge the recordings into the map",
        "merge" => "merge the recordings in the record directory into the map",
        "predict" => "print the test files the changes select",
        "run" => "run the selected test files with the project's own command",
        "compare" => "report failing test files that the prediction did not select (escapes)",
        "replay" => "predict each of the last N merges or commits of the base branch"
      }.freeze

      RECORD_BANNER = <<~TEXT.freeze
        Usage: minitest-changed record [-- COMMAND...]

        Runs COMMAND (default: record_command) with #{Recorder::ENV_KEY} set to the
        record directory, then merges the recordings into the map. To record by hand:

          #{Recorder::ENV_KEY}=#{Config::DEFAULTS["record_dir"]} bundle exec rake test
          minitest-changed merge

        The project must require "minitest/changed" at the top of test/test_helper.rb.
      TEXT

      COMPARE_BANNER = <<~TEXT.freeze
        Usage: minitest-changed compare [--failures FILE] [--run] [TEST_FILE...]

        Compares the test files that failed in a full run with the current prediction.
        A failing file the prediction did not select is an escape; the exit status is 1
        when there is one. --run runs full_command with #{FailureLog::ENV_KEY} set first.
      TEXT

      def self.start(argv, out: $stdout, err: $stderr) = new(out: out, err: err).start(argv)

      def initialize(out: $stdout, err: $stderr)
        @out = out
        @err = err
        @root = Dir.pwd
        @config_path = nil
      end

      def start(argv)
        argv = argv.dup
        global.order!(argv)
        command = argv.shift
        return usage(command ? 1 : 0, command && "unknown command: #{command}") unless COMMANDS.key?(command)

        send("cmd_#{command}", argv)
      rescue Error, OptionParser::ParseError => e
        @err.puts "minitest-changed: #{e.message}"
        1
      end

      private

      def config = @config ||= Config.load(@root, path: @config_path)

      def global
        parser = OptionParser.new("Usage: minitest-changed [-C DIR] [-c FILE] COMMAND [options]")
        place_options(parser)
        parser.on("-v", "--version") { exit say(VERSION) }
        parser.on("-h", "--help") { exit usage(0) }
        parser
      end

      # The options that say where the project and its configuration are.
      def place_options(parser)
        parser.on("-C", "--root DIR", "project root (default: current directory)") { |dir| @root = File.expand_path(dir) }
        parser.on("-c", "--config FILE", "configuration file (default: #{Config::FILE})") { |file| @config_path = file }
      end

      def usage(code, message = nil)
        @err.puts message if message
        io = code.zero? ? @out : @err
        io.puts global.help, "", "Commands:"
        COMMANDS.each { |name, text| io.puts "  #{name.ljust(8)} #{text}" }
        io.puts "", "Run `minitest-changed COMMAND --help` for a command's options."
        code
      end

      # Prints a line and returns the exit status for success.
      def say(text)
        @out.puts text
        0
      end

      # Takes a command's options out of argv into a hash, keyed by long option name,
      # over `defaults`. The block declares the options on the parser it is given.
      def options(argv, banner, defaults = {})
        chosen = defaults.dup
        parser = OptionParser.new(banner)
        yield parser if block_given?
        parser.parse!(argv, into: chosen)
        chosen
      end

      # Runs a command in the project root with extra environment. True when it succeeded.
      def run_in_root(env, command) = Dir.chdir(config.root) { system(env, *command) }

      def cmd_record(argv)
        options(argv, RECORD_BANNER)
        command = argv.empty? ? Shellwords.split(config.record_command) : argv
        dir = config.record_path
        Store.clear(dir)
        recorded = run_in_root({ Recorder::ENV_KEY => dir }, command)
        @err.puts "minitest-changed: the recording run failed; the map still records what ran" unless recorded
        write_map(Store.merge(dir))
        recorded ? 0 : 1
      end

      def cmd_merge(argv)
        defaults = { dir: config.record_dir, out: config.map }
        chosen = options(argv, "Usage: minitest-changed merge [--dir DIR] [--out PATH]", defaults) do |parser|
          parser.on("--dir DIR", "record directory (default: #{defaults[:dir]})")
          parser.on("--out PATH", "map to write (default: #{defaults[:out]})")
        end
        dir, out = chosen.values_at(:dir, :out).map { |path| File.expand_path(path, config.root) }
        write_map(Store.merge(dir), out)
      end

      def write_map(map, path = config.map_path)
        map.write(path)
        say "minitest-changed: wrote #{Changed.relative(path, config.root)} (#{map.description})"
      end

      def cmd_predict(argv)
        banner = "Usage: minitest-changed predict [--format files|explain|json] [--base BRANCH]"
        chosen = options(argv, banner, format: "files") do |parser|
          parser.on("--format FORMAT", Prediction::FORMATS.keys, "output format (default: files)")
          parser.on("--base BRANCH", "base branch (default: base_branch or origin/HEAD)")
        end
        prediction = Changed.predict(config, base: chosen[:base])
        format = chosen[:format]
        prediction.warnings.each { |warning| @err.puts "minitest-changed: warning: #{warning}" } unless format == "explain"
        @out.print prediction.render(format)
        0
      end

      def cmd_run(argv)
        chosen = options(argv, "Usage: minitest-changed run [--dry-run] [--base BRANCH]") do |parser|
          parser.on("--dry-run", "print the command instead of running it")
          parser.on("--base BRANCH", "base branch")
        end
        prediction = Changed.predict(config, base: chosen[:base])
        command = run_command(prediction)
        return say("minitest-changed: no test file selected; nothing to run") unless command

        @err.puts "minitest-changed: running #{prediction.headline}"
        return say(Shellwords.join(command)) if chosen[:'dry-run']

        run_in_root({}, command) ? 0 : 1
      end

      # The command for a prediction, as words; nil when it selects nothing.
      def run_command(prediction)
        return config.full_suite_command if prediction.everything?

        files = prediction.files
        config.selection_command(files) unless files.empty?
      end

      def cmd_compare(argv)
        chosen = options(argv, COMPARE_BANNER) do |parser|
          parser.on("--failures FILE", "JSON list (or one per line) of failing test files")
          parser.on("--run", "run full_command to find the failures")
          parser.on("--base BRANCH", "base branch")
        end
        comparison = Comparison.new(Changed.predict(config, base: chosen[:base]), failing_files(argv, chosen))
        @out.print comparison.report
        comparison.escapes.empty? ? 0 : 1
      end

      # The failing test files from the arguments, from --failures and from --run, together.
      def failing_files(named, chosen)
        path = chosen[:failures]
        files = named.dup
        files.concat(FailureLog.read(File.expand_path(path, config.root))) if path
        files.concat(run_for_failures) if chosen[:run]
        files.uniq.sort
      end

      # Runs the whole suite with the failure log on and returns the failing test files.
      def run_for_failures
        Dir.mktmpdir("minitest-changed") do |dir|
          path = File.join(dir, "failures.json")
          run_in_root({ FailureLog::ENV_KEY => path }, config.full_suite_command)
          File.exist?(path) ? FailureLog.read(path) : []
        end
      end

      def cmd_replay(argv)
        banner = "Usage: minitest-changed replay [-n N] [--base BRANCH] [--all-commits | --branch-commits] [--format text|json]"
        chosen = options(argv, banner, n: 50, format: "text") do |parser|
          parser.on("-n N", Integer, "number of commits (default: 50)")
          parser.on("--base BRANCH", "branch to walk (default: base_branch or origin/HEAD)")
          parser.on("--all-commits", "replay every first-parent commit, not only merges")
          parser.on("--branch-commits", "replay the commits made on branches: every commit that is not a merge")
          parser.on("--format FORMAT", %w[text json])
        end
        rows = replay_rows(chosen)
        say(chosen[:format] == "json" ? Replay.json(rows) : Replay.text(rows))
      end

      def replay_rows(chosen)
        map = Map.load(config.map_path) or raise Error, "no map at #{config.map}; record one first"
        git = Git.new(config.root)
        base = [chosen[:base], config.base_branch, git.default_base, "HEAD"].compact.first
        filter = Replay.filter(chosen)
        Replay.new(config: config, map: map, git: git).rows(base: base, count: chosen[:n], filter: filter)
      end
    end
  end
end
