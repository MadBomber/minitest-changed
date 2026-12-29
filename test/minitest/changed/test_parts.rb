# frozen_string_literal: true

require "test_helper"

# The small pieces the commands are built from, each on its own.
class TestParts < Minitest::Test
  Changed = Minitest::Changed

  def test_plural
    assert_equal(["0 files", "1 file", "2 files"], [0, 1, 2].map { |count| Changed.plural(count, "file") })
  end

  def test_selection_command_puts_the_files_at_the_placeholder_or_the_end
    files = %w[test/a_test.rb test/b_test.rb]

    assert_equal ["runner", *files, "-v"], config("run_command" => "runner {files} -v").selection_command(files)
    assert_equal ["runner", "-v", *files], config("run_command" => "runner -v").selection_command(files)
  end

  def test_full_suite_command_is_split_into_words
    assert_equal ["rake", "test", "a b"], config("full_command" => "rake test 'a b'").full_suite_command
  end

  def test_hunk_lines
    assert_equal [7, 8, 9], Changed::Diff.hunk_lines(7, 3)
    assert_equal [7, 8], Changed::Diff.hunk_lines(7, 0), "an insertion touches the lines on both sides"
  end

  def test_a_change_with_unknown_old_lines_touches_everything
    change = Changed::Diff::Change

    assert change.new(old_lines: nil).touches?([1])
    assert change.new(old_lines: [1, 2]).touches?([2, 3])
    refute change.new(old_lines: []).touches?([1])
  end

  # TestFiles, without a recording: the classes below were opened before any watch began.
  class Macro < Minitest::Test
    def self.make(name) = define_method(name) { nil }
  end

  class MadeByMacro < Macro
    make :test_made
  end
  Minitest::Runnable.runnables.delete(Macro)
  Minitest::Runnable.runnables.delete(MadeByMacro)

  def test_files_notes_only_test_classes_in_project_files
    files = Changed::TestFiles.new(config({}))
    files.note(MadeByMacro, File.join(Dir.pwd, "test/a_test.rb"))
    files.note(MadeByMacro, File.join(Dir.pwd, "test/a_test.rb"))
    files.note(MadeByMacro, File.join(Dir.pwd, "test/b_test.rb"))
    files.note(MadeByMacro, "/elsewhere/c_test.rb")
    files.note(String, File.join(Dir.pwd, "test/d_test.rb"))
    files.note(Kernel, File.join(Dir.pwd, "test/e_test.rb"))

    assert_equal %w[test/a_test.rb test/b_test.rb], files.class_files(MadeByMacro)
    assert_empty files.class_files(String).grep(/d_test/)
  end

  def test_files_falls_back_to_where_ruby_says_a_class_was_defined
    files = Changed::TestFiles.new(config({}))

    assert_equal ["test/minitest/changed/test_parts.rb"], files.class_files(MadeByMacro)
    assert_empty files.class_files(Class.new(Minitest::Test).tap { |klass| Minitest::Runnable.runnables.delete(klass) })
  end

  def test_files_puts_a_macro_made_test_in_a_file_its_class_is_written_in
    files = Changed::TestFiles.new(config("test_globs" => ["test/titles/*_test.rb", "test/minitest/**/test_*.rb"]))
    test = MadeByMacro.new(:test_made)

    assert_equal "test/minitest/changed/test_parts.rb", files.for(test), "method and class are written in this file"
    files.note(MadeByMacro, File.join(Dir.pwd, "test/titles/names_test.rb"))
    assert_equal "test/titles/names_test.rb", files.for(test), "the class is written elsewhere, the method is not"
  end

  def test_watch_sees_a_class_opened_afterwards
    files = Changed::TestFiles.new(config({})).watch
    klass = eval("class WatchedTest < Minitest::Test; self; end", binding, File.join(Dir.pwd, "test/watched_test.rb")) # rubocop:disable Style/EvalWithLocation
    Minitest::Runnable.runnables.delete(klass)

    assert_equal ["test/watched_test.rb"], files.class_files(klass)
  end

  def test_median_of_nothing_is_nil
    assert_nil Changed::Replay.median([])
  end

  def test_tally_puts_the_most_frequent_first
    assert_equal [["b", 2], ["a", 1], ["c", 1]], Changed::Replay.tally(%w[c b a b]).to_a
  end

  def test_replay_filter_follows_the_options
    replay = Changed::Replay

    assert_equal replay::MERGES, replay.filter({})
    assert_equal replay::EVERY_COMMIT, replay.filter('all-commits': true)
    assert_equal replay::BRANCH_COMMITS, replay.filter('all-commits': true, 'branch-commits': true)
  end

  def test_a_row_weighs_its_selection_by_tests
    row = Changed::Replay::Row.for("0123456789abcdef", "subject")
    row.everything = false

    assert_in_delta 0.25, row.weigh(2, 8).test_share
    assert_nil row.weigh(0, 0).test_share, "a map without test counts gives no share"
    row.everything = true
    assert_in_delta 1.0, row.weigh(2, 8).test_share, 0.001, "a fallback runs every test"
  end

  def test_a_row_that_could_not_be_replayed_is_a_fallback
    row = Changed::Replay::Row.for("0123456789abcdef", nil).failed("git said no")

    assert_equal ["0123456789ab", "", true, "git said no", "could not be replayed"],
                 row.to_h.values_at(:commit, :subject, :everything, :reason, :rule)
  end

  def test_median
    assert_in_delta 0.4, Changed::Replay.median([1.0, 0.2, 0.4])
    assert_in_delta 0.3, Changed::Replay.median([0.4, 0.2])
  end

  def test_comparison_reports_escapes
    comparison = Changed::Comparison.new(prediction("test/a_test.rb"), %w[test/a_test.rb test/b_test.rb])

    assert_equal ["test/b_test.rb"], comparison.escapes
    assert_equal <<~TEXT, comparison.report
      selected: 1 of 3 test files
      failing:  2 test files
        selected test/a_test.rb
        ESCAPE   test/b_test.rb
      escapes:  1
    TEXT
  end

  def test_nothing_escapes_a_prediction_of_everything
    everything = Changed::Prediction.everything(%w[test/a_test.rb], "no map")

    assert_empty Changed::Comparison.new(everything, ["test/z_test.rb"]).escapes
    assert_equal "everything (no map)", everything.headline
  end

  def test_render_gives_each_format
    selected = prediction("test/a_test.rb")

    assert_equal "test/a_test.rb\n", selected.render("files")
    assert_equal "", prediction.render("files")
    assert_equal ["test/a_test.rb"], JSON.parse(selected.render("json"))["files"]
    assert_match(%r{\Aselected 1 of 3 test files:\n  test/a_test\.rb  \(why\)\n\z}, selected.render("explain"))
  end

  def test_failure_log_reads_a_json_list_or_lines
    Dir.mktmpdir do |dir|
      path = File.join(dir, "failures")
      File.write(path, '["test/a_test.rb"]')
      assert_equal ["test/a_test.rb"], Changed::FailureLog.read(path)
      File.write(path, "test/a_test.rb\n\n test/b_test.rb \n")
      assert_equal %w[test/a_test.rb test/b_test.rb], Changed::FailureLog.read(path)
    end
  end

  SOURCE = <<~'RUBY'
    module Sample
      # About the list.
      LIST = [
        "a",
        "b"
      ].freeze
      TEXT = <<~WORDS
        one #{LIST.size}
        two
      WORDS
      HANDLERS = {
        short: ->(x) { x + 1 },
        long: ->(x) {
          x + 2
        },
      }.freeze
      COUNT =
        LIST.size
      def self.one = 1

      def self.two(first,
                   second)
        first + second
      end

      [1].each do |number|
        puts number
      end
    end
  RUBY

  def test_statements_take_a_statement_of_several_lines_whole
    statements = Changed::Statements.parse(SOURCE)

    assert_equal [3, 4, 5, 6], statements.complete([4]), "coverage counts this array on its second line"
    assert_equal [7, 8, 9, 10], statements.complete([7]), "a heredoc ends where its closing word is"
    assert_equal [17, 18], statements.complete([18])
    assert_equal [1], statements.complete([1]), "a module's body and the comment in it are not the module line"
    assert_equal [21, 22], statements.complete([21]), "a method's parameters, not its body"
    assert_equal [2, 20, 30], statements.complete([30, 2, 20]), "lines of no statement stay as they are"
  end

  def test_statements_leave_a_body_that_did_not_run_out_of_its_statement
    statements = Changed::Statements.parse(SOURCE)

    assert_equal [11, 12, 13, 15, 16], statements.complete([12]), "the lambda of several lines runs later"
    assert_equal [14], statements.complete([14])
    assert_equal [26], statements.complete([26]), "the block and its end are not the line that calls it"
  end

  def test_statements_tell_the_load_from_what_runs_later
    statements = Changed::Statements.parse(SOURCE)

    assert_equal [1, 3, 19, 21, 26, 27], statements.load_lines([1, 3, 19, 21, 23, 26, 27])
    refute statements.later?([1, 3, 12, 19, 21, 26]), "one line holds a body and the statement that makes it"
    assert statements.later?([23]), "a method body"
    assert statements.later?([14]), "a lambda body"
    assert statements.later?([27]), "a block body"
  end

  def test_statements_are_nil_for_what_cannot_be_read_as_ruby
    assert_nil Changed::Statements.parse("def broken(")
    assert_nil Changed::Statements.read(File.join(Dir.pwd, "no/such/file.rb"))
  end

  def test_line_numbers_are_the_lines_that_ran
    assert_equal [2, 4], Changed::Strategies::Coverage.line_numbers([nil, 1, 0, 3])
  end

  def test_recorder_state_starts_empty_and_counts_runs
    state = Changed::Recorder::State.fresh

    assert_empty state
    refute_predicate state, :stale?
    state.count_run("test/a_test.rb")
    assert_equal 1, state.runs
    assert_equal({ "test/a_test.rb" => 1 }, state.counts)
    refute_empty state
  end

  private

  def config(settings) = Changed::Config.new(root: Dir.pwd, settings: settings)

  def prediction(*selected)
    Changed::Prediction.new(all_tests: %w[test/a_test.rb test/b_test.rb test/c_test.rb]).tap do |prediction|
      selected.each { |file| prediction.select(file, "why") }
    end
  end
end
