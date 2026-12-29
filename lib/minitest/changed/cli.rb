# frozen_string_literal: true

require "optparse"
require "shellwords"
require "json"
require "tmpdir"
require_relative "../changed"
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
        "replay" => "predict each of the last N merges into the base branch"
      }.freeze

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
        OptionParser.new do |o|
          o.banner = "Usage: minitest-changed [-C DIR] [-c FILE] COMMAND [options]"
          o.on("-C", "--root DIR", "project root (default: current directory)") { |dir| @root = File.expand_path(dir) }
          o.on("-c", "--config FILE", "configuration file (default: #{Config::FILE})") { |file| @config_path = file }
          o.on("-v", "--version") { @out.puts VERSION; exit 0 }
          o.on("-h", "--help") { exit usage(0) }
        end
      end

      def usage(code, message = nil)
        @err.puts message if message
        io = code.zero? ? @out : @err
        io.puts global.help
        io.puts "\nCommands:"
        COMMANDS.each { |name, text| io.puts format("  %-8s %s", name, text) }
        io.puts "\nRun `minitest-changed COMMAND --help` for a command's options."
        code
      end

      def cmd_record(argv)
        parser = OptionParser.new do |o|
          o.banner = <<~TEXT
            Usage: minitest-changed record [-- COMMAND...]

            Runs COMMAND (default: record_command, "#{config.record_command}") with
            #{Recorder::ENV_KEY} set to the record directory, then merges the recordings
            into the map. To record by hand instead:

              #{Recorder::ENV_KEY}=#{config.record_dir} bundle exec rake test
              minitest-changed merge

            The project must require "minitest/changed" at the top of test/test_helper.rb.
          TEXT
        end
        parser.parse!(argv)
        command = argv.empty? ? Shellwords.split(config.record_command) : argv
        dir = config.record_path
        Store.clear(dir)
        ok = Dir.chdir(config.root) { system({ Recorder::ENV_KEY => dir }, *command) }
        @err.puts "minitest-changed: the recording run failed; the map still records what ran" unless ok
        write_map(Store.merge(dir))
        ok ? 0 : 1
      end

      def cmd_merge(argv)
        dir = config.record_path
        out_path = config.map_path
        OptionParser.new do |o|
          o.banner = "Usage: minitest-changed merge [--dir DIR] [--out PATH]"
          o.on("--dir DIR", "record directory (default: #{config.record_dir})") { |d| dir = File.expand_path(d, config.root) }
          o.on("--out PATH", "map to write (default: #{config.map})") { |p| out_path = File.expand_path(p, config.root) }
        end.parse!(argv)
        write_map(Store.merge(dir), out_path)
        0
      end

      def write_map(map, path = config.map_path)
        map.write(path)
        @out.puts "minitest-changed: wrote #{Changed.relative(path, config.root)} " \
                  "(#{map.tests.size} test files, #{map.metadata["tests"]} tests, commit #{map.commit.to_s[0, 12]})"
      end

      def cmd_predict(argv)
        output = "files"
        base = nil
        OptionParser.new do |o|
          o.banner = "Usage: minitest-changed predict [--format files|explain|json] [--base BRANCH]"
          o.on("--format FORMAT", %w[files explain json], "output format (default: files)") { |f| output = f }
          o.on("--base BRANCH", "base branch (default: base_branch or origin/HEAD)") { |b| base = b }
        end.parse!(argv)
        prediction = Changed.predict(config, base: base)
        prediction.warnings.each { |w| @err.puts "minitest-changed: warning: #{w}" } unless output == "explain"
        case output
        when "files" then prediction.files.each { |file| @out.puts file }
        when "explain" then @out.print prediction.explain
        when "json" then @out.puts prediction.to_json
        end
        0
      end

      def cmd_run(argv)
        dry_run = false
        base = nil
        OptionParser.new do |o|
          o.banner = "Usage: minitest-changed run [--dry-run] [--base BRANCH]"
          o.on("--dry-run", "print the command instead of running it") { dry_run = true }
          o.on("--base BRANCH", "base branch") { |b| base = b }
        end.parse!(argv)
        prediction = Changed.predict(config, base: base)
        command = run_command(prediction)
        if command.nil?
          @out.puts "minitest-changed: no test file selected; nothing to run"
          return 0
        end
        summary = prediction.everything? ? "everything (#{prediction.everything_reasons.first})" : "#{prediction.files.size} of #{prediction.all_tests.size} test files"
        @err.puts "minitest-changed: running #{summary}"
        if dry_run
          @out.puts Shellwords.join(command)
          return 0
        end
        Dir.chdir(config.root) { system(*command) } ? 0 : 1
      end

      def run_command(prediction)
        return Shellwords.split(config.full_command) if prediction.everything?
        return nil if prediction.files.empty?

        words = Shellwords.split(config.run_command)
        index = words.index("{files}")
        index ? words[0...index] + prediction.files + words[(index + 1)..] : words + prediction.files
      end

      def cmd_compare(argv)
        failures_path = nil
        run_full = false
        base = nil
        OptionParser.new do |o|
          o.banner = <<~TEXT
            Usage: minitest-changed compare [--failures FILE] [--run] [TEST_FILE...]

            Compares the test files that failed in a full run with the current prediction.
            A failing file the prediction did not select is an escape; the exit status is 1
            when there is one. --run runs full_command with #{FailureLog::ENV_KEY} set first.
          TEXT
          o.on("--failures FILE", "JSON list (or one per line) of failing test files") { |f| failures_path = f }
          o.on("--run", "run full_command to find the failures") { run_full = true }
          o.on("--base BRANCH", "base branch") { |b| base = b }
        end.parse!(argv)

        prediction = Changed.predict(config, base: base)
        failures = argv.dup
        failures.concat(read_failures(File.expand_path(failures_path, config.root))) if failures_path
        failures.concat(run_for_failures) if run_full
        failures = failures.uniq.sort

        escapes = prediction.everything? ? [] : failures - prediction.files
        @out.puts "selected: #{prediction.everything? ? "everything" : "#{prediction.files.size} of #{prediction.all_tests.size} test files"}"
        @out.puts "failing:  #{failures.size} test file#{"s" unless failures.size == 1}"
        failures.each { |file| @out.puts "  #{escapes.include?(file) ? "ESCAPE  " : "selected"} #{file}" }
        @out.puts "escapes:  #{escapes.size}"
        escapes.empty? ? 0 : 1
      end

      def read_failures(path)
        text = File.read(path)
        JSON.parse(text)
      rescue JSON::ParserError
        text.lines.map(&:strip).reject(&:empty?)
      end

      def run_for_failures
        Dir.mktmpdir("minitest-changed") do |dir|
          path = File.join(dir, "failures.json")
          Dir.chdir(config.root) { system({ FailureLog::ENV_KEY => path }, *Shellwords.split(config.full_command)) }
          File.exist?(path) ? JSON.parse(File.read(path)) : []
        end
      end

      def cmd_replay(argv)
        count = 50
        base = nil
        merges_only = true
        output = "text"
        OptionParser.new do |o|
          o.banner = "Usage: minitest-changed replay [-n N] [--base BRANCH] [--all-commits] [--format text|json]"
          o.on("-n N", Integer, "number of merges (default: 50)") { |n| count = n }
          o.on("--base BRANCH", "branch to walk (default: base_branch or origin/HEAD)") { |b| base = b }
          o.on("--all-commits", "replay every first-parent commit, not only merges") { merges_only = false }
          o.on("--format FORMAT", %w[text json]) { |f| output = f }
        end.parse!(argv)

        map = Map.load(config.map_path) or raise Error, "no map at #{config.map}; record one first"
        git = Git.new(config.root)
        base ||= config.base_branch || git.default_base || "HEAD"
        rows = Replay.new(config: config, map: map, git: git).rows(base: base, count: count, merges_only: merges_only)
        summary = Replay.summary(rows)
        if output == "json"
          @out.puts JSON.pretty_generate("rows" => rows.map(&:to_h), "summary" => summary)
        else
          rows.each do |row|
            selection = row.everything ? "everything (#{row.reason})" : "#{row.selected}/#{row.total}"
            @out.puts format("%s %4d changed  %-40s %s", row.commit, row.changed, selection, row.subject[0, 50])
          end
          @out.puts summary.map { |k, v| "#{k}: #{v}" }.join("  ")
        end
        0
      end
    end
  end
end
