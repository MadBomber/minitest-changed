# frozen_string_literal: true

require "set"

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

        def to_h = { "path" => path, "status" => status.to_s, "old_path" => old_path }.compact
      end

      STATUS = { "A" => :added, "D" => :deleted, "R" => :renamed, "C" => :added }.freeze

      attr_reader :git

      def initialize(git)
        @git = git
      end

      # Changes from `from` to `to`; with `to` nil, to the working tree plus untracked files.
      def changes(from:, to: nil, scope: :map)
        revs = [from, to].compact
        hunks = self.class.parse_hunks(git.run("diff", "-U0", "-M", "--no-color", "--no-ext-diff", *revs, "--"))
        entries = self.class.parse_name_status(git.run("diff", "--name-status", "-z", "-M", "--no-color", *revs, "--"))
        list = entries.map do |status, old, new|
          old_rel = old && git.relative(old)
          Change.new(
            path: git.relative(new),
            status: status,
            old_path: status == :renamed ? old_rel : nil,
            old_lines: old_lines_for(status, hunks, old || new),
            scope: scope
          )
        end
        if to.nil?
          git.run("ls-files", "--others", "--exclude-standard", "-z").split("\0").each do |path|
            list << Change.new(path: git.relative(path), status: :added, old_lines: [], scope: scope)
          end
        end
        list.sort_by(&:path)
      end

      # Changes for a prediction: everything since the map's commit, plus the files the
      # branch changed since its merge base with `base` that are unchanged since the map.
      def for_prediction(map_commit:, base: nil)
        list = changes(from: map_commit)
        return list unless base && git.commit?(base)

        seen = list.flat_map { |c| [c.path, c.old_path] }.compact.to_set
        fork_point = git.merge_base(base, "HEAD")
        changes(from: fork_point, scope: :base).each do |change|
          next if seen.include?(change.path)

          list << change.tap { |c| c.old_lines = [] }
        end
        list.sort_by(&:path)
      end

      def old_lines_for(status, hunks, path)
        case status
        when :added then []
        when :renamed then hunks[path] || []
        else hunks[path]
        end
      end

      # `git diff --name-status -z` output into [status, old_path, new_path] triples.
      def self.parse_name_status(output)
        tokens = output.split("\0")
        entries = []
        until tokens.empty?
          code = tokens.shift
          status = STATUS.fetch(code[0], :modified)
          if %w[R C].include?(code[0])
            old, new = tokens.shift(2)
            entries << (status == :renamed ? [status, old, new] : [status, nil, new])
          else
            path = tokens.shift
            entries << [status, status == :added ? nil : path, path]
          end
        end
        entries
      end

      # `git diff -U0` output into { old_path => [touched old line numbers] }.
      # A pure insertion after line n touches n and n + 1, so code added next to
      # a line that ran at boot counts as touching it.
      def self.parse_hunks(output)
        result = Hash.new { |h, k| h[k] = Set.new }
        current = nil
        output.each_line do |line|
          case line
          when %r{\A--- (?:a/(.*)|/dev/null)$}
            current = Regexp.last_match(1)&.chomp&.delete_suffix("\t")
          when /\A@@ -(\d+)(?:,(\d+))? \+\d+(?:,\d+)? @@/
            next unless current

            start = Regexp.last_match(1).to_i
            count = (Regexp.last_match(2) || "1").to_i
            lines = count.zero? ? [start, start + 1] : (start...(start + count)).to_a
            result[current].merge(lines)
          end
        end
        result.transform_values { |set| set.to_a.sort }
      end
    end
  end
end
