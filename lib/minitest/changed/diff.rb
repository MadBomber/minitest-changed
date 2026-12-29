# frozen_string_literal: true

module Minitest
  module Changed
    # Files changed between a commit and the working tree (or another commit).
    class Diff
      # path: path now; old_path: path at the `from` side for renames;
      # old_lines: line numbers at the `from` side the change touches, nil if unknown;
      # scope: :map for changes since the map's commit, :base for branch changes
      # that leave the file as it was when the map was recorded.
      Change = Struct.new(:path, :status, :old_path, :old_lines, :scope, keyword_init: true) do
        def added? = status == :added
        def deleted? = status == :deleted
        def renamed? = status == :renamed
        def modified? = status == :modified

        # Where the file was at the `from` side; the path the map knows it by.
        def source_path = old_path || path

        # Whether the change touches any of the given old line numbers. Unknown lines count as touching.
        def touches?(lines) = old_lines.nil? || old_lines.intersect?(lines)

        # Why the tests that used this file are selected.
        def used_reason = deleted? ? "deleted; the tests used it" : "the tests used it"

        def to_h = { "path" => path, "status" => status.to_s, "old_path" => old_path }.compact
      end

      STATUS = { "A" => :added, "D" => :deleted, "R" => :renamed, "C" => :added }.freeze

      # Status letters that `git diff --name-status` follows with two paths.
      PAIRED = %w[R C].freeze

      # Old lines of a file the diff has no hunk for. Otherwise unknown (nil): a binary file or a mode change.
      NO_HUNK = { added: [], renamed: [] }.freeze

      FILE_HEADER = %r{\A--- (?:a/(.*)|/dev/null)$}
      HUNK_HEADER = /\A@@ -(\d+)(?:,(\d+))? \+\d+(?:,\d+)? @@/

      attr_reader :git

      def initialize(git)
        @git = git
      end

      # Changes from `from` to `to`; with `to` nil, to the working tree plus untracked files.
      def changes(from:, to: nil, scope: :map)
        revs = [from, to].compact
        hunks = Diff.parse_hunks(git.run("diff", "-U0", "-M", "--no-color", "--no-ext-diff", *revs, "--"))
        entries = Diff.parse_name_status(git.run("diff", "--name-status", "-z", "-M", "--no-color", *revs, "--"))
        list = entries.map { |entry| change_for(entry, hunks, scope) }
        list.concat(untracked(scope)) unless to
        list.sort_by(&:path)
      end

      # Changes for a prediction: everything since the map's commit, plus the files the
      # branch changed since its merge base with `base` that are unchanged since the map.
      def for_prediction(map_commit:, base: nil)
        list = changes(from: map_commit)
        return list unless base && git.commit?(base)

        seen = list.flat_map { |change| [change.path, change.old_path] }.compact.to_set
        branch = changes(from: git.merge_base(base, "HEAD"), scope: :base).reject { |change| seen.include?(change.path) }
        branch.each { |change| change.old_lines = [] }
        (list + branch).sort_by(&:path)
      end

      # A Change from one [status, old_path, new_path] entry of parse_name_status.
      def change_for(entry, hunks, scope)
        status, old, new = entry
        Change.new(
          path: git.relative(new),
          status: status,
          old_path: (git.relative(old) if status == :renamed),
          old_lines: hunks.fetch(old) { NO_HUNK[status] },
          scope: scope
        )
      end

      # Files git does not track and does not ignore, as added files.
      def untracked(scope)
        git.run("ls-files", "--others", "--exclude-standard", "-z").split("\0").map do |path|
          Change.new(path: git.relative(path), status: :added, old_lines: [], scope: scope)
        end
      end

      # `git diff --name-status -z` output into [status, old_path, new_path] triples.
      # old_path is nil for an added or copied file.
      def self.parse_name_status(output)
        tokens = output.split("\0")
        entries = []
        entries << next_entry(tokens) until tokens.empty?
        entries
      end

      # Takes one entry's tokens off the front of the list.
      def self.next_entry(tokens)
        code = tokens.shift[0]
        status = STATUS.fetch(code, :modified)
        return pair_entry(status, *tokens.shift(2)) if PAIRED.include?(code)

        path = tokens.shift
        [status, (path unless status == :added), path]
      end

      def self.pair_entry(status, old, new) = [status, (old if status == :renamed), new]

      # `git diff -U0` output into { old_path => [touched old line numbers] }.
      def self.parse_hunks(output)
        result = Hash.new { |hash, path| hash[path] = Set.new }
        current = nil
        output.each_line do |line|
          if (header = line.match(FILE_HEADER))
            current = header[1]&.chomp&.delete_suffix("\t")
          elsif current && (hunk = line.match(HUNK_HEADER))
            result[current].merge(hunk_lines(hunk[1].to_i, (hunk[2] || 1).to_i))
          end
        end
        result.transform_values { |set| set.to_a.sort }
      end

      # The old line numbers a hunk header names. A pure insertion after line n touches n
      # and n + 1, so code added next to a line that ran at boot counts as touching it.
      def self.hunk_lines(start, count)
        count.zero? ? [start, start + 1] : (start...(start + count)).to_a
      end
    end
  end
end
