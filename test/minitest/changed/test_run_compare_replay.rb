# frozen_string_literal: true

require "test_helper"
require "yaml"

# The `run` command: hands the selected test files to the project's own command.
class TestRun < Minitest::Test
  include SampleProject::TestCase

  def test_a_seeded_fault_is_caught_by_the_selective_run
    edit("lib/sample/calculator.rb") { |s| s.sub("a * b", "a - b") }
    out, status = cli(@project, "run")

    refute status.success?, out
    assert_match(/running 2 of 5 test files/, out)
    assert_match(/CalculatorTest#test_multiply/, out)
    assert_match(/^4 runs, /, out)
  end

  def test_a_harmless_change_passes_and_runs_only_the_selected_files
    edit("lib/sample/formatter.rb") { |s| s.sub("capitalize", "capitalize.itself") }
    out, status = cli(@project, "run")

    assert status.success?, out
    assert_match(/running 2 of 5 test files/, out)
    assert_match(/ 0 failures, 0 errors/, out)
  end

  def test_no_change_runs_nothing
    out, status = cli(@project, "run")

    assert status.success?, out
    assert_match(/no test file selected; nothing to run/, out)
    refute_match(/\d+ runs, /, out)
  end

  def test_dry_run_prints_run_command_with_the_selected_files_and_runs_nothing
    edit("lib/sample/calculator.rb") { |s| s.sub("a * b", "a - b") }
    out, status = cli(@project, "run", "--dry-run")

    assert status.success?, out
    assert_match(%r{^ruby -Ilib -Itest -e .* test/calculator_test\.rb test/inventory_test\.rb$}, out)
    refute_match(/\d+ runs, /, out)
  end

  def test_files_replace_the_placeholder_wherever_it_is_in_run_command
    edit("lib/sample/calculator.rb") { |s| s.sub("a * b", "a - b") }
    out, status = cli(@project, "-c", alternate_config("run_command" => "runner {files} --verbose"), "run", "--dry-run")

    assert status.success?, out
    assert_match(%r{^runner test/calculator_test\.rb test/inventory_test\.rb --verbose$}, out)
  end

  def test_a_fallback_runs_full_command
    write("config/settings.yml", "a: 1\n")
    out, status = cli(@project, "run", "--dry-run")

    assert status.success?, out
    assert_match(%r{running everything \(config/settings\.yml: not in the map\)}, out)
    assert_includes out, Shellwords.join(Shellwords.split(config.full_command))
  end

  def test_a_fallback_run_executes_the_whole_suite
    write("config/settings.yml", "a: 1\n")
    everything, status = cli(@project, "run")
    assert status.success?, everything
    full, status = run_sample_suite(@project)
    assert status.success?, full

    assert_equal full[/^\d+ runs, \d+ assertions/], everything[/^\d+ runs, \d+ assertions/]
  end
end

# The `compare` command: failures of a full run against the prediction.
class TestCompare < Minitest::Test
  include SampleProject::TestCase

  def test_a_fault_hidden_from_the_map_shows_up_as_an_escape
    # Coverage does not see File.read, so the map does not know the greeter reads this file.
    edit("data/greeting.txt") { "Hi\n" }
    out, status = cli(@project, "-c", alternate_config("unmapped_ok" => ["data/**"]), "compare", "--run")

    refute status.success?, out
    assert_match(/^selected: 0 of 5 test files$/, out)
    assert_match(/^failing:  1 test file$/, out)
    assert_match(%r{^  ESCAPE   test/greeter_test\.rb$}, out)
    assert_match(/^escapes:  1$/, out)
  end

  def test_a_fault_the_prediction_selects_is_not_an_escape
    edit("lib/sample/calculator.rb") { |s| s.sub("a * b", "a - b") }
    out, status = cli(@project, "compare", "--run")

    assert status.success?, out
    assert_match(/^selected: 2 of 5 test files$/, out)
    assert_match(/^failing:  2 test files$/, out)
    assert_match(%r{^  selected test/calculator_test\.rb$}, out)
    assert_match(%r{^  selected test/inventory_test\.rb$}, out)
    assert_match(/^escapes:  0$/, out)
  end

  def test_a_passing_full_run_has_no_failures_and_no_escapes
    out, status = cli(@project, "compare", "--run")

    assert status.success?, out
    assert_match(/^failing:  0 test files$/, out)
    assert_match(/^escapes:  0$/, out)
  end

  def test_failing_files_given_as_arguments_are_compared
    edit("lib/sample/calculator.rb") { |s| s.sub("a * b", "a - b") }
    out, status = cli(@project, "compare", "test/calculator_test.rb", "test/greeter_test.rb")

    refute status.success?, out
    assert_match(%r{^  selected test/calculator_test\.rb$}, out)
    assert_match(%r{^  ESCAPE   test/greeter_test\.rb$}, out)
    assert_match(/^escapes:  1$/, out)
  end

  def test_failures_are_read_from_a_json_list
    File.write(File.join(@tmp, "failures.json"), JSON.generate(["test/version_test.rb"]))
    out, status = cli(@project, "compare", "--failures", File.join(@tmp, "failures.json"))

    refute status.success?, out
    assert_match(%r{^  ESCAPE   test/version_test\.rb$}, out)
  end

  def test_failures_are_read_from_a_file_with_one_path_per_line
    File.write(File.join(@tmp, "failures.txt"), "test/version_test.rb\n\n  test/greeter_test.rb\n")
    out, status = cli(@project, "compare", "--failures", File.join(@tmp, "failures.txt"))

    refute status.success?, out
    assert_match(/^failing:  2 test files$/, out)
    assert_match(/^escapes:  2$/, out)
  end

  def test_nothing_escapes_a_prediction_that_selects_everything
    write("config/settings.yml", "a: 1\n")
    out, status = cli(@project, "compare", "test/greeter_test.rb")

    assert status.success?, out
    assert_match(/^selected: everything$/, out)
    assert_match(%r{^  selected test/greeter_test\.rb$}, out)
    assert_match(/^escapes:  0$/, out)
  end
end

# The failure log `compare --run` reads.
class TestFailureLog < Minitest::Test
  include SampleProject::TestCase

  def test_a_full_run_writes_the_failing_test_files
    edit("lib/sample/calculator.rb") { |s| s.sub("a * b", "a - b") }
    path = File.join(@tmp, "log", "failures.json")
    out, status = run_sample_suite(@project, env: { Minitest::Changed::FailureLog::ENV_KEY => path })

    refute status.success?, out
    assert_equal ["test/calculator_test.rb", "test/inventory_test.rb"], JSON.parse(File.read(path))
  end

  def test_a_passing_run_writes_an_empty_list
    path = File.join(@tmp, "failures.json")
    out, status = run_sample_suite(@project, env: { Minitest::Changed::FailureLog::ENV_KEY => path })

    assert status.success?, out
    assert_equal [], JSON.parse(File.read(path))
  end

  def test_report_merges_with_the_list_another_process_wrote
    path = File.join(@tmp, "failures.json")
    File.write(path, JSON.generate(["test/b_test.rb"]))
    log = Minitest::Changed::FailureLog.new(path, root: @project)
    log.files << "test/a_test.rb" << "test/b_test.rb"
    log.report

    assert_equal ["test/a_test.rb", "test/b_test.rb"], JSON.parse(File.read(path))
  end
end

# The `replay` command: the current map against past commits.
class TestReplay < Minitest::Test
  include SampleProject::TestCase

  Row = Minitest::Changed::Replay::Row

  def test_each_commit_is_predicted_from_its_first_parent
    edit("lib/sample/formatter.rb") { |s| s.sub("capitalize", "capitalize.itself") }
    formatter = commit!(@project, "formatter")
    write("config/settings.yml", "a: 1\n")
    settings = commit!(@project, "settings")

    out, status = cli(@project, "replay", "--all-commits", "-n", "2", "--format", "json")
    assert status.success?, out
    data = JSON.parse(out)
    newest, older = data.fetch("rows")

    assert_equal [settings[0, 12], "settings", 1, true], newest.values_at("commit", "subject", "changed", "everything")
    assert_match(/not in the map/, newest["reason"])
    assert_equal [formatter[0, 12], "formatter", 1, 2, 5, false],
                 older.values_at("commit", "subject", "changed", "selected", "total", "everything")
    assert_equal ["config/settings.yml", "not in the map", 7, 7], newest.values_at("file", "rule", "selected_tests", "total_tests")
    assert_equal [nil, 2, 7], older.values_at("file", "selected_tests", "total_tests")
    assert_equal(
      {
        "commits" => 2, "median_share" => 0.7, "median_test_share" => 0.643, "fallbacks" => 1, "fallback_rate" => 0.5,
        "fallback_reasons" => { "not in the map" => 1 }, "fallback_files" => { "config/settings.yml" => 1 }
      },
      data["summary"]
    )
  end

  def test_the_text_output_tallies_the_reasons_for_everything
    write("config/settings.yml", "a: 1\n")
    commit!(@project, "settings")
    out, status = cli(@project, "replay", "--all-commits", "-n", "1")

    assert status.success?, out
    assert_includes out, "fallback reasons:\n     1  not in the map\nfallback files:\n     1  config/settings.yml\n"
  end

  # Issue 3: a base branch that takes its work as merges has nearly nothing else on its first-parent line.
  def test_branch_commits_replays_the_commits_made_on_a_branch
    git!(@project, "checkout", "-q", "-b", "feature")
    edit("lib/sample/formatter.rb") { |s| s.sub("capitalize", "capitalize.itself") }
    commit!(@project, "formatter")
    write("NOTES.md", "notes\n")
    commit!(@project, "notes")
    git!(@project, "checkout", "-q", "main")
    git!(@project, "merge", "-q", "--no-ff", "-m", "Merge feature", "feature")

    assert_equal ["Merge feature", "initial"], replayed_subjects("--all-commits")
    assert_equal %w[notes formatter initial], replayed_subjects("--branch-commits")
    assert_equal %w[notes formatter], replayed_subjects("--branch-commits", "-n", "2")
  end

  def test_only_merges_are_replayed_by_default
    git!(@project, "checkout", "-q", "-b", "feature")
    edit("lib/sample/formatter.rb") { |s| s.sub("capitalize", "capitalize.itself") }
    commit!(@project, "formatter")
    git!(@project, "checkout", "-q", "main")
    git!(@project, "merge", "-q", "--no-ff", "-m", "Merge feature", "feature")

    out, status = cli(@project, "replay")
    assert status.success?, out
    rows = out.lines.grep(/ changed /)

    assert_equal 1, rows.size
    assert_match(%r{\A\h{12}\s+1 changed\s+2/5\s+Merge feature$}, rows.first)
    assert_match(/^commits: 1  median_share: 0\.4  median_test_share: 0\.286  fallbacks: 0  fallback_rate: 0\.0$/, out)
    refute_match(/fallback reasons/, out)
  end

  def test_the_first_commit_is_compared_with_an_empty_tree
    out, status = cli(@project, "replay", "--all-commits", "--format", "json")
    assert status.success?, out
    row = JSON.parse(out).fetch("rows").first

    assert_equal "initial", row["subject"]
    assert_operator row["changed"], :>, 10, "every file of the first commit is a change"
    refute_match(/git .* failed/, row["reason"].to_s)
  end

  def test_no_commits_to_replay_reports_none
    out, status = cli(@project, "replay")

    assert status.success?, out
    assert_equal "commits: 0\n", out
  end

  def test_a_missing_map_is_an_error
    delete("tmp/minitest-changed/map.json")
    out, status = cli(@project, "replay")

    refute status.success?, out
    assert_match(/no map at .*record one first/, out)
  end

  def test_summary_of_no_rows
    assert_equal({ "commits" => 0 }, Minitest::Changed::Replay.summary([]))
  end

  def test_summary_takes_the_median_share_and_counts_fallbacks
    rows = [row(1, 5), row(5, 5, everything: true, rule: "not in the map", file: "a.yml"), row(2, 5)]

    assert_equal(
      {
        "commits" => 3, "median_share" => 0.4, "fallbacks" => 1, "fallback_rate" => 0.333,
        "fallback_reasons" => { "not in the map" => 1 }, "fallback_files" => { "a.yml" => 1 }
      },
      Minitest::Changed::Replay.summary(rows)
    )
  end

  def test_a_row_with_no_test_files_counts_as_a_full_share
    assert_equal 1.0, row(0, 0).share
  end

  private

  def row(selected, total, **rest)
    Row.new(commit: "c", subject: "s", changed: 1, selected: selected, total: total, everything: false, **rest)
  end

  def replayed_subjects(*options)
    out, status = cli(@project, "replay", "--format", "json", *options)
    assert status.success?, out
    JSON.parse(out).fetch("rows").map { |row| row["subject"] }
  end
end
