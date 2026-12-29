# frozen_string_literal: true

require "shellwords"
require "yaml"

module Minitest
  module Changed
    # Settings from `.minitest-changed.yml` in the project root, over defaults.
    class Config
      FILE = ".minitest-changed.yml"

      GLOB_FLAGS = File::FNM_PATHNAME | File::FNM_EXTGLOB | File::FNM_DOTMATCH

      DEFAULTS = {
        "test_globs" => ["test/**/*_test.rb", "test/**/test_*.rb"],
        "test_exclude" => ["**/test_helper.rb", "test/fixtures/**"],
        "base_branch" => nil,
        "map" => "tmp/minitest-changed/map.json",
        "record_dir" => "tmp/minitest-changed/record",
        "full_suite_on" => [
          "Gemfile", "Gemfile.lock", "*.gemspec", FILE,
          "test/test_helper.rb", "db/migrate/**", "db/schema.rb", "db/structure.sql"
        ],
        "always_run" => [],
        "unmapped_ok" => ["**/*.md", "LICENSE*", ".gitignore"],
        "max_changed_files" => 200,
        "max_map_age_days" => 14,
        "record_exclude" => ["vendor/**", "tmp/**", ".bundle/**"],
        "rules" => [],
        "naming" => [],
        "record_command" => "bundle exec rake test",
        "full_command" => "bundle exec rake test",
        "run_command" => "bundle exec ruby -Itest -Ilib -e 'files = ARGV.select { |a| a.end_with?(\".rb\") }; ARGV.replace(ARGV - files); files.each { |f| require File.expand_path(f) }' {files}"
      }.freeze

      attr_reader :root, :path, :settings

      def self.load(root = Dir.pwd, path: nil)
        root = File.expand_path(root)
        path = File.expand_path(path || FILE, root)
        settings = File.exist?(path) ? YAML.safe_load_file(path) || {} : {}
        raise Error, "#{path} must hold a mapping" unless settings.is_a?(Hash)

        new(root: root, settings: settings, path: path)
      end

      def initialize(root:, settings: {}, path: nil)
        @root = File.expand_path(root)
        @path = path
        unknown = settings.keys.map(&:to_s) - DEFAULTS.keys
        raise Error, "unknown setting(s) in #{FILE}: #{unknown.join(", ")}" if unknown.any?

        @settings = DEFAULTS.merge(settings.transform_keys(&:to_s))
      end

      DEFAULTS.each_key do |key|
        define_method(key) { settings[key] }
      end

      def map_path = File.expand_path(map, root)

      def record_path = File.expand_path(record_dir, root)

      def test_file?(path) = match?(test_globs, path) && !match?(test_exclude, path)

      def full_suite?(path) = match?(full_suite_on, path)

      def unmapped_ok?(path) = match?(unmapped_ok, path)

      def record_excluded?(path) = match?(record_exclude, path)

      def match?(globs, path)
        Array(globs).any? { |glob| File.fnmatch?(self.class.expand_glob(glob), path, GLOB_FLAGS) }
      end

      # A glob ending in "/**" means everything below that directory, at any depth.
      # File.fnmatch? alone reads a trailing "**" as one path level.
      def self.expand_glob(glob) = glob.end_with?("/**") ? "#{glob}/*" : glob

      # Every test file in the project, relative to the root, sorted.
      def test_files
        Array(test_globs).flat_map { |glob| Dir.glob(glob, base: root) }.uniq.reject { |path| match?(test_exclude, path) }.sort
      end

      def expand_tests(globs)
        all = test_files
        Array(globs).flat_map { |glob| all.select { |file| match?(glob, file) } }.uniq.sort
      end

      def always_run_tests = expand_tests(always_run)

      # The command for the whole suite, as words.
      def full_suite_command = Shellwords.split(full_command)

      # The command for a selection, as words: run_command with the files in place of
      # "{files}", or appended when it has no placeholder.
      def selection_command(files)
        words = Shellwords.split(run_command)
        index = words.index("{files}")
        index ? words[0...index] + files + words[(index + 1)..] : words + files
      end

      # Test files named by declared rules whose `files` globs match the path.
      def declared_tests(path)
        Array(rules).select { |rule| match?(rule.fetch("files"), path) }
                    .flat_map { |rule| expand_tests(rule.fetch("tests")) }.uniq.sort
      end

      # Test files a new source file maps to by a naming rule, e.g.
      #   { "source" => "lib/**/*.rb", "test" => "test/**/{name}_test.rb" }
      def named_tests(path)
        name = File.basename(path, ".*")
        Array(naming).select { |rule| match?(rule.fetch("source"), path) }
                     .flat_map { |rule| expand_tests(rule.fetch("test").gsub("{name}", name)) }.uniq.sort
      end
    end
  end
end
