# frozen_string_literal: true

require "open3"
require "pathname"

module Minitest
  module Changed
    # The few git commands the gem needs, run in the project root.
    class Git
      # The object git gives every repository for a tree with no files.
      EMPTY_TREE = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"

      attr_reader :root

      def initialize(root)
        @root = File.expand_path(root)
      end

      def run(*args)
        out, err, status = Open3.capture3("git", "-C", root, "-c", "core.quotePath=false", *args)
        raise Error, "git #{args.join(" ")} failed: #{err.strip}" unless status.success?

        out
      end

      def ok?(*)
        _out, _err, status = Open3.capture3("git", "-C", root, *)
        status.success?
      end

      def repository? = ok?("rev-parse", "--git-dir")

      def head = run("rev-parse", "HEAD").strip

      def commit?(rev) = ok?("cat-file", "-e", "#{rev}^{commit}")

      def resolve(rev) = run("rev-parse", "--verify", "#{rev}^{commit}").strip

      def commit_time(rev) = run("show", "-s", "--format=%cI", rev).strip

      # What a commit is compared with to see what it changed: its first parent, or
      # for a commit without one, the empty tree.
      def parent(sha)
        first = "#{sha}^1"
        commit?(first) ? first : EMPTY_TREE
      end

      def merge_base(left, right) = run("merge-base", left, right).strip

      def toplevel = @toplevel ||= run("rev-parse", "--show-toplevel").strip

      # Content of a root-relative path at a revision, or nil if absent there.
      def show(rev, path)
        out, _err, status = Open3.capture3("git", "-C", root, "show", "#{rev}:./#{path}", binmode: true)
        status.success? ? out : nil
      end

      # Turns a path relative to the repository top level into one relative to the project root.
      def relative(path)
        top = Pathname.new(toplevel)
        base = Pathname.new(File.realpath(root))
        (top + path).relative_path_from(base).to_s
      end

      # The branch to compare against when none is configured.
      def default_base
        origin = run("symbolic-ref", "--quiet", "--short", "refs/remotes/origin/HEAD").strip rescue nil
        return origin if origin && !origin.empty?

        %w[main master].find { |name| ok?("rev-parse", "--verify", "--quiet", "refs/heads/#{name}") }
      end
    end
  end
end
