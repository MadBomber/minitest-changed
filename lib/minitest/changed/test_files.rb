# frozen_string_literal: true

module Minitest
  module Changed
    # Says which test file a test belongs to: the file a selection has to run to run it.
    #
    # That is a file in which the test's class is written, not always the file in which
    # the test method is. A method inherited from a base class, and a method a base class's
    # macro defines in a subclass, are both written in the base class's file, and that
    # file run alone runs neither. So this watches, from the start of a recording, in
    # which files each test class is opened.
    class TestFiles
      CONSTANT_NAME = /\A[A-Z]\w*(::[A-Z]\w*)*\z/

      attr_reader :config

      def initialize(config)
        @config = config
        @paths = Paths.new(config.root)
        @opened = Hash.new { |hash, klass| hash[klass] = [] }
        @trace = TracePoint.new(:class) { |point| note(point.self, point.path) }
      end

      # Watches every class opened from now on. Test files load after this.
      def watch
        @trace.enable unless @trace.enabled?
        self
      end

      # A class's body was opened in a file. Only test classes in project files are kept.
      def note(klass, path)
        return unless klass.is_a?(Class) && klass < Minitest::Test

        file = @paths.relative(path)
        list = @opened[klass]
        list << file unless file.nil? || list.include?(file)
      end

      # The project files a class is written in, in the order they were opened. For a class
      # opened before the watch began, the one file Ruby remembers; for a class without a
      # name of its own (Class.new, a spec's describe block), none.
      def class_files(klass)
        seen = @opened.fetch(klass, [])
        return seen unless seen.empty?

        [@paths.relative(TestFiles.location(klass))].compact
      end

      # Where Ruby says the class was first defined, or nil.
      def self.location(klass)
        name = klass.name
        return nil unless name&.match?(CONSTANT_NAME)

        Object.const_source_location(name)&.first
      rescue NameError
        nil
      end

      # Where the test method is written, as an absolute path, or nil.
      def self.method_file(test)
        test.method(test.name).source_location&.first
      rescue NameError
        nil
      end

      # The test file a test belongs to.
      #
      # - The method's file, when the class is written there too. This is the usual case,
      #   and the right one for a class reopened in several files.
      # - Otherwise a test file the class is written in: the method is inherited, or was
      #   defined by a macro in another file.
      # - Otherwise the method's file: the class has no file (an anonymous class) or is
      #   written outside the test files.
      def for(test)
        absolute = TestFiles.method_file(test)
        written = @paths.relative(absolute)
        own = class_files(test.class)
        return written if written && own.include?(written)

        candidates = [*own, written].compact
        candidates.find { |path| config.test_file?(path) } || candidates.first || absolute || "unknown"
      end
    end
  end
end
