# frozen_string_literal: true

module Minitest
  module Changed
    # Absolute paths into paths relative to the project root.
    class Paths
      def initialize(root)
        root = File.expand_path(root)
        real = File.realpath(root) rescue root
        @prefixes = [root, real].uniq.map { |dir| "#{dir}/" }
      end

      # nil when the path is outside the root.
      def relative(path)
        return nil unless path

        path = File.expand_path(path)
        prefix = @prefixes.find { |dir| path.start_with?(dir) }
        prefix && path.delete_prefix(prefix)
      end
    end
  end
end
