# frozen_string_literal: true

module Minitest
  module Changed
    # Reads `git diff -U0` output into { old_path => [touched old line numbers] }.
    class Hunks
      # The line that starts a file's section of a diff. No line of a hunk's body can
      # look like it: those start with "+", "-" or "\".
      FILE_START = "diff --git "
      FILE_HEADER = %r{\A--- (?:a/(.*)|/dev/null)$}
      HUNK_HEADER = /\A@@ -(\d+)(?:,(\d+))? \+\d+(?:,\d+)? @@/

      def self.parse(output) = new.read(output).to_h

      # The old line numbers a hunk header names. A pure insertion after line n touches n
      # and n + 1, so code added next to a line that ran at boot counts as touching it.
      def self.lines(start, count) = count.zero? ? [start, start + 1] : (start...(start + count)).to_a

      def initialize
        @lines = Hash.new { |hash, path| hash[path] = Set.new }
        @current = nil
        @awaiting_header = false
      end

      def read(output)
        output.each_line { |line| take(line) }
        self
      end

      # A "--- a/path" line names a file only as the first such line after FILE_START;
      # anywhere else it is a removed line whose text happens to start with "-- a/".
      def take(line)
        if line.start_with?(FILE_START)
          start_file
        elsif @awaiting_header && (header = line.match(FILE_HEADER))
          name_file(header[1])
        elsif @current && (hunk = line.match(HUNK_HEADER))
          @lines[@current].merge(Hunks.lines(hunk[1].to_i, (hunk[2] || 1).to_i))
        end
      end

      def to_h = @lines.transform_values { |set| set.to_a.sort }

      private

      def start_file
        @current = nil
        @awaiting_header = true
      end

      # nil for a file that did not exist before (--- /dev/null): it has no old lines.
      def name_file(path)
        @current = path&.chomp&.delete_suffix("\t")
        @awaiting_header = false
      end
    end
  end
end
