# frozen_string_literal: true

require "prism"

module Minitest
  module Changed
    # The statements of one Ruby file and the lines each is written on, from the parse.
    #
    # Coverage counts a statement on one of its lines only. A constant written over
    # several lines (a heredoc, a long array) runs at load as a whole, so the recorder
    # asks here for the other lines. It also asks which lines are inside a method or a
    # block, to tell the lines that run while a file loads from the lines that run later.
    class Statements
      # Nodes with a body: statements that are counted by themselves, and do not belong
      # to the statement around them. Each with the readers of its body and of the place
      # that closes it (nil when the body just ends).
      BODIES = {
        Prism::DefNode => %i[body end_keyword_loc],
        Prism::BlockNode => %i[body closing_loc],
        Prism::LambdaNode => %i[body closing_loc],
        Prism::ClassNode => %i[body end_keyword_loc],
        Prism::ModuleNode => %i[body end_keyword_loc],
        Prism::SingletonClassNode => %i[body end_keyword_loc],
        Prism::IfNode => %i[statements end_keyword_loc],
        Prism::UnlessNode => %i[statements end_keyword_loc],
        Prism::ElseNode => %i[statements end_keyword_loc],
        Prism::WhileNode => %i[statements closing_loc],
        Prism::UntilNode => %i[statements closing_loc],
        Prism::ForNode => %i[statements end_keyword_loc],
        Prism::BeginNode => %i[statements end_keyword_loc],
        Prism::EnsureNode => %i[statements end_keyword_loc],
        Prism::RescueNode => [:statements, nil],
        Prism::WhenNode => [:statements, nil],
        Prism::InNode => [:statements, nil]
      }.freeze

      # A heredoc's text is after the line it is named on, outside the node's own place
      # in the file; only the place that closes it says where it ends.
      HEREDOCS = [
        Prism::StringNode, Prism::InterpolatedStringNode, Prism::XStringNode, Prism::InterpolatedXStringNode
      ].freeze

      METHODS = [Prism::DefNode].freeze
      BLOCKS = [Prism::BlockNode, Prism::LambdaNode].freeze

      # nil when the file cannot be read or is not valid Ruby.
      def self.read(path)
        parse(File.binread(path))
      rescue SystemCallError
        nil
      end

      def self.parse(source)
        result = Prism.parse(source)
        new(result.value, source) if result.success?
      end

      def initialize(program, source)
        @source = source.b
        @last_lines = {}.compare_by_identity
        @bodies = Hash.new { |hash, type| hash[type] = [] }
        @statements = []
        bodies_in(program)
      end

      # The lines, with every line of each statement that has one of them. Sorted.
      def complete(lines)
        ran = lines.to_set
        @statements.each_with_object(ran.dup) do |written, all|
          all.merge(written) if written.any? { |line| ran.include?(line) }
        end.sort
      end

      # Of the lines that ran while the file was loaded and used, those outside every
      # method body: the lines of the load. A block may have run at the load or later,
      # and counts as the load here, which is the side that selects more.
      def load_lines(lines) = lines.reject { |line| inside?(METHODS, line) }

      # Whether any of the lines is in a method or a block, which can run after the load.
      def later?(lines) = lines.any? { |line| inside?(METHODS + BLOCKS, line) }

      # Whether the line is in the body of a node of one of the types.
      def inside?(types, line) = types.any? { |type| @bodies[type].any? { |body| body.cover?(line) } }

      private

      # The line ranges of the bodies in a node, its own included. On the way, notes
      # the lines of each statement that is written on more than one.
      def bodies_in(node)
        statements = node.is_a?(Prism::StatementsNode)
        found = node.compact_child_nodes.flat_map do |child|
          inner = bodies_in(child)
          note_statement(child, inner) if statements
          inner
        end
        own = body_of(node)
        own ? found << own : found
      end

      def note_statement(node, bodies)
        lines = (node.location.start_line..last_line(node)).reject { |line| bodies.any? { |body| body.cover?(line) } }
        @statements << lines if lines.size > 1
      end

      # The lines of a node's body, or nil: from the line after its heading, so a body
      # that starts on the heading's last line leaves that line to the node
      # (`LIST.map { |item| item }`, `def name = value`).
      def body_of(node)
        type = node.class
        reader, closer = BODIES[type]
        body = reader && node.public_send(reader)
        return unless body

        range = (heading_end(node, body) + 1)..body_end(body, closer && node.public_send(closer))
        @bodies[type] << range
        range
      end

      # The last line of what a node has before its body: a name, parameters, a condition.
      def heading_end(node, body)
        before = node.compact_child_nodes.take_while { |child| !child.equal?(body) }
        [node.location.start_line, *before.map { |part| part.location.end_line }].max
      end

      # The last line of a body: the line that closes it, unless more of the statement
      # is written after the closing word (`}.freeze`, `end, other: 1`).
      def body_end(body, closing)
        return last_line(body) unless closing

        line = closing.start_line
        from = closing.end_offset
        rest = @source.byteslice(from...(@source.index("\n", from) || @source.bytesize))
        rest.match?(/\A\s*(#|\z)/) ? line : line - 1
      end

      # The last line a node is written on, the text of the heredocs in it included.
      def last_line(node)
        @last_lines[node] ||= begin
          closing = node.closing_loc if HEREDOCS.include?(node.class)
          inner = node.compact_child_nodes.map { |child| last_line(child) }
          [node.location.end_line, closing&.start_line, *inner].compact.max
        end
      end
    end
  end
end
