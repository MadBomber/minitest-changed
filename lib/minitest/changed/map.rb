# frozen_string_literal: true

require "json"
require "time"
require "fileutils"

module Minitest
  module Changed
    # The record of which project files each test file used, and of the lines run at boot.
    #
    #   metadata: commit, commit_time, ruby, minitest, tests (number of test runs)
    #   boot:     { "lib/a.rb" => [1, 2, 5] }
    #   tests:    { "test/a_test.rb" => ["lib/a.rb"] }
    #   runs:     { "test/a_test.rb" => 12 }   the number of tests each test file ran
    class Map
      SECTIONS = %w[metadata boot tests runs].freeze

      attr_reader :metadata, :boot, :tests, :runs

      def self.load(path)
        return nil unless File.exist?(path)

        data = JSON.parse(File.read(path))
        new(**SECTIONS.to_h { |section| [section.to_sym, data[section] || {}] })
      rescue JSON::ParserError => e
        raise Error, "#{path} is not a valid map: #{e.message}"
      end

      def initialize(metadata: {}, boot: {}, tests: {}, runs: {})
        @metadata = metadata
        @boot = boot.to_h { |file, lines| [file, lines.uniq.sort] }.sort.to_h
        @tests = tests.to_h { |file, used| [file, used.uniq.sort] }.sort.to_h
        @runs = runs.sort.to_h
      end

      def commit = metadata["commit"]

      def short_commit = commit.to_s[0, 12]

      # What `record` and `merge` print about the map they wrote.
      def description = "#{tests.size} test files, #{metadata["tests"]} tests, commit #{short_commit}"

      def commit_time
        time = metadata["commit_time"]
        Time.iso8601(time) if time
      rescue ArgumentError
        nil
      end

      # Age in days, measured from the commit the map describes.
      def age_days(now = Time.now)
        time = commit_time
        time && ((now - time) / 86_400.0)
      end

      # Test files that executed or read the source file.
      def users(path) = users_index.fetch(path, [])

      def booted?(path) = boot.key?(path)

      # The number of tests the given test files ran when the map was recorded.
      # A test file the map does not know counts as none.
      def runs_in(files) = files.sum { |file| runs.fetch(file, 0) }

      def total_runs = runs.values.sum

      def to_h = { "metadata" => metadata.sort.to_h, "boot" => boot, "tests" => tests, "runs" => runs }

      # Byte for byte the same for the same content: keys sorted, lists sorted.
      def to_json(*) = "#{JSON.pretty_generate(to_h)}\n"

      def write(path)
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, to_json)
      end

      private

      def users_index
        @users_index ||= tests.each_with_object(Hash.new { |hash, file| hash[file] = [] }) do |(test, used), index|
          used.each { |file| index[file] << test }
        end.transform_values(&:sort)
      end
    end
  end
end
