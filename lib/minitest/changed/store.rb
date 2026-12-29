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
        Dir.glob(File.join(dir, PART_GLOB)).map { |path| [path, JSON.parse(File.read(path))] }
      end

      def merge(dir)
        recorded = parts(dir)
        check(recorded, dir)
        data = recorded.map(&:last)
        Map.new(metadata: merged_metadata(data), boot: collect(data, "boot"), tests: collect(data, "tests"), runs: tally(data))
      end

      # Raises unless the parts exist, recorded without error, and describe one commit.
      def check(recorded, dir)
        raise Error, "no recordings in #{dir}; run the tests with MINITEST_CHANGED_RECORD=#{dir}" if recorded.empty?

        errors = recorded.filter_map { |path, part| "#{File.basename(path)}: #{part["error"]}" if part["error"] }
        raise Error, "recording failed, no map written:\n  #{errors.join("\n  ")}" if errors.any?

        commits = recorded.map { |_path, part| part.dig("metadata", "commit") }.uniq
        raise Error, "recordings name different commits: #{commits.inspect}" if commits.size > 1
      end

      # One section ("boot" or "tests") of every part, as { file => all the lists joined }.
      def collect(data, section)
        data.each_with_object(Hash.new { |hash, file| hash[file] = [] }) do |part, merged|
          part.fetch(section, {}).each { |file, list| merged[file].concat(list) }
        end
      end

      # The "runs" section of every part, as { test file => its tests in all parts }.
      def tally(data)
        data.each_with_object(Hash.new(0)) do |part, total|
          part.fetch("runs", {}).each { |file, count| total[file] += count }
        end
      end

      # The first part's metadata, with the test runs of all parts added up.
      def merged_metadata(data)
        runs = data.sum { |part| part.dig("metadata", "tests").to_i }
        data.first.fetch("metadata", {}).merge("tests" => runs)
      end
    end
  end
end
