# frozen_string_literal: true

require "json"
require "fileutils"
require "securerandom"

module Minitest
  module Changed
    # One JSON file per recording process in the record directory; `merge` joins them into a map.
    module Store
      PART_GLOB = "part-*.json"

      module_function

      def write_part(dir, data)
        FileUtils.mkdir_p(dir)
        path = File.join(dir, "part-#{Process.pid}-#{SecureRandom.hex(4)}.json")
        File.write(path, JSON.generate(data))
        path
      end

      def clear(dir)
        Dir.glob(File.join(dir, PART_GLOB)).each { |path| File.delete(path) }
      end

      def parts(dir)
        Dir.glob(File.join(dir, PART_GLOB)).sort.map { |path| [path, JSON.parse(File.read(path))] }
      end

      def merge(dir)
        parts = parts(dir)
        raise Error, "no recordings in #{dir}; run the tests with MINITEST_CHANGED_RECORD=#{dir}" if parts.empty?

        errors = parts.filter_map { |path, part| "#{File.basename(path)}: #{part["error"]}" if part["error"] }
        raise Error, "recording failed, no map written:\n  #{errors.join("\n  ")}" if errors.any?

        commits = parts.map { |_, part| part.dig("metadata", "commit") }.uniq
        raise Error, "recordings name different commits: #{commits.inspect}" if commits.size > 1

        boot = Hash.new { |h, k| h[k] = [] }
        tests = Hash.new { |h, k| h[k] = [] }
        runs = 0
        parts.each do |_, part|
          part.fetch("boot", {}).each { |file, lines| boot[file].concat(lines) }
          part.fetch("tests", {}).each { |file, used| tests[file].concat(used) }
          runs += part.dig("metadata", "tests").to_i
        end

        metadata = parts.first[1].fetch("metadata", {}).merge("tests" => runs)
        Map.new(metadata: metadata, boot: boot, tests: tests)
      end
    end
  end
end
