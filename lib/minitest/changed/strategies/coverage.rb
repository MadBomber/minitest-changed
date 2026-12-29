# frozen_string_literal: true

require "coverage"

module Minitest
  module Changed
    module Strategies
      # Project files whose executed lines changed between two snapshots of Ruby's line coverage.
      # Uses Coverage.peek_result only, never Coverage.result, so it runs beside SimpleCov.
      class Coverage
        def initialize(root:, exclude: ->(_path) { false })
          @paths = Paths.new(root)
          @exclude = exclude
        end

        # Starts line coverage unless something (SimpleCov) already did. Returns :started or :existing.
        def start
          return :existing if ::Coverage.running?

          ::Coverage.start(lines: true)
          :started
        end

        # { "lib/a.rb" => [nil, 1, 0, ...] } for project files only.
        def snapshot
          ::Coverage.peek_result.each_with_object({}) do |(abs, data), out|
            rel = @paths.relative(abs)
            next if rel.nil? || @exclude.call(rel)

            lines = self.class.lines(data)
            raise Error, "coverage is not counting lines for #{rel} (oneshot_lines or branches only); recording needs line counts" unless lines

            out[rel] = lines
          end
        end

        def self.lines(data)
          case data
          when Array then data
          when Hash then data[:lines]
          end
        end

        # Files with any line run more times in `after` than in `before`.
        def self.touched(before, after)
          after.filter_map do |file, counts|
            prev = before[file]
            file if counts.each_with_index.any? { |count, index| count && count > ((prev && prev[index]) || 0) }
          end.sort
        end

        # { file => [line numbers that ran] }, 1-based.
        def self.executed_lines(snapshot)
          snapshot.each_with_object({}) do |(file, counts), out|
            lines = line_numbers(counts)
            out[file] = lines if lines.any?
          end
        end

        # The numbers of the lines that ran, 1-based, from one file's counts.
        def self.line_numbers(counts)
          counts.each_with_index.filter_map { |count, index| index + 1 if count&.positive? }
        end
      end
    end
  end
end
