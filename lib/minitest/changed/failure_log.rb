# frozen_string_literal: true

require "json"
require "fileutils"

module Minitest
  module Changed
    # A reporter that writes the test files with failing or erroring tests, as a JSON list,
    # to the file MINITEST_CHANGED_FAILURES names. `compare` reads it.
    class FailureLog < Minitest::AbstractReporter
      ENV_KEY = "MINITEST_CHANGED_FAILURES"

      attr_reader :path, :files

      # The failing test files a file lists: a JSON list, or one path per line.
      def self.read(path)
        text = File.read(path)
        JSON.parse(text)
      rescue JSON::ParserError
        text.lines.map(&:strip).reject(&:empty?)
      end

      def initialize(path, root: Dir.pwd)
        super()
        @path = File.expand_path(path, root)
        @paths = Paths.new(root)
        @files = Set.new
      end

      def record(result)
        return if result.passed? || result.skipped?

        location = result.source_location&.first
        @files << (@paths.relative(location) || location || result.klass.to_s)
      end

      # Several processes may share the file, so the list is merged under a lock.
      def report
        FileUtils.mkdir_p(File.dirname(path))
        File.open(path, File::RDWR | File::CREAT) do |file|
          file.flock(File::LOCK_EX)
          existing = begin
            JSON.parse(file.read)
          rescue JSON::ParserError
            []
          end
          file.rewind
          file.truncate(0)
          file.write(JSON.generate((existing + files.to_a).uniq.sort))
        end
      end
    end
  end
end
