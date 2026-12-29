# frozen_string_literal: true

require "ripper"

module Minitest
  module Changed
    # Decides whether two versions of a Ruby file differ only in whitespace and comments,
    # by comparing their syntax trees with positions removed.
    module RubySource
      MAGIC_COMMENT = /\A#.*\b(frozen_string_literal|encoding|coding|warn_indent|shareable_constant_value)\s*:/i

      module_function

      def equivalent?(old_source, new_source)
        return false if old_source.nil? || new_source.nil?

        old_text, new_text = [old_source, new_source].map { |source| source.dup.force_encoding(Encoding::UTF_8) }
        old_text == new_text || same_program?(old_text, new_text)
      rescue ArgumentError, EncodingError
        false
      end

      # Whether two different texts parse to the same syntax tree.
      def same_program?(old_text, new_text)
        texts = [old_text, new_text]
        # Line numbers and the data section are visible to the program.
        return false if texts.any? { |text| text.match?(/^__END__$|__LINE__/) }
        return false unless magic_comments(old_text) == magic_comments(new_text)

        old_tree, new_tree = texts.map { |text| Ripper.sexp(text) }
        !old_tree.nil? && !new_tree.nil? && strip(old_tree) == strip(new_tree)
      end

      def magic_comments(source)
        source.each_line
              .take_while { |line| line.strip.empty? || line.lstrip.start_with?("#") }
              .map(&:strip)
              .grep(MAGIC_COMMENT)
      end

      # Removes the [line, column] from scanner events such as [:@ident, "foo", [1, 4]].
      def strip(node)
        return node unless node.is_a?(Array)

        if node[0].is_a?(Symbol) && node[0].to_s.start_with?("@")
          node[0..1]
        else
          node.map { |child| strip(child) }
        end
      end
    end
  end
end
