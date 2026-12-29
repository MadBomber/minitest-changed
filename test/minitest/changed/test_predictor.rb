# frozen_string_literal: true

require "test_helper"

# One test per row of the prediction rules table in README.md.
class TestPredictor < Minitest::Test
  include SampleProject::TestCase

  ALL = %w[
    test/calculator_test.rb test/formatter_test.rb test/greeter_test.rb
    test/inventory_test.rb test/version_test.rb
  ].freeze

  def test_no_change_selects_nothing
    prediction = predict
    refute prediction.everything?
    assert_empty prediction.files
  end

  def test_a_missing_map_selects_everything
    delete("tmp/minitest-changed/map.json")
    assert_everything(predict, /no map/)
  end

  def test_a_map_without_a_commit_selects_everything
    rewrite_map { |data| data["metadata"].delete("commit") }
    assert_everything(predict, /names no commit/)
  end

  def test_a_map_whose_commit_git_cannot_find_selects_everything
    rewrite_map { |data| data["metadata"]["commit"] = "0" * 40 }
    assert_everything(predict, /not in this repository/)
  end

  def test_a_full_suite_file_selects_everything
    edit("test/test_helper.rb") { |s| "#{s}\n$sample_flag = true\n" }
    assert_everything(predict, /full_suite_on/)
  end

  def test_more_than_max_changed_files_selects_everything
    edit("lib/sample/calculator.rb") { |s| s.sub("a + b", "b + a") }
    edit("lib/sample/formatter.rb") { |s| s.sub('join(" ")', "join(' ')") }
    assert_everything(predict("max_changed_files" => 1), /more than max_changed_files/)
  end

  def test_a_change_to_a_line_that_ran_at_boot_selects_everything
    edit("lib/sample/version.rb") { |s| s.sub("1.0.0", "1.0.1") }
    assert_everything(predict, %r{lib/sample/version.rb: changes a line that ran at boot})
  end

  def test_a_changed_test_file_selects_that_file
    edit("test/formatter_test.rb") { |s| s.sub("ada lovelace", "Ada lovelace") }
    assert_selects ["test/formatter_test.rb"], predict
  end

  def test_a_new_test_file_selects_that_file
    write("test/extra_test.rb", "require_relative 'test_helper'\n")
    assert_selects ["test/extra_test.rb"], predict
  end

  def test_a_deleted_test_file_selects_nothing
    delete("test/version_test.rb")
    assert_selects [], predict
  end

  def test_a_declared_rule_selects_its_test_files
    edit("data/greeting.txt") { "Hi\n" }
    rules = [{ "files" => "data/**", "tests" => ["test/greeter_test.rb"] }]
    assert_selects ["test/greeter_test.rb"], predict("rules" => rules)
  end

  def test_a_source_file_in_the_map_selects_the_test_files_that_used_it
    edit("lib/sample/calculator.rb") { |s| s.sub("a * b", "b * a") }
    assert_selects ["test/calculator_test.rb", "test/inventory_test.rb"], predict
  end

  # A file with no boot lines: one a test loaded, in a map recorded before 0.0.4.
  def test_a_deleted_source_file_in_the_map_selects_the_test_files_that_used_it
    recorded = JSON.parse(File.read(config.map_path))
    recorded["boot"].delete("lib/sample/report.rb")
    File.write(config.map_path, JSON.generate(recorded))
    delete("lib/sample/report.rb")
    prediction = predict
    assert_selects ["test/inventory_test.rb"], prediction
    assert_match(/deleted/, prediction.reasons["test/inventory_test.rb"].first)
  end

  def test_a_new_source_file_under_a_naming_rule_selects_the_matching_test_file
    write("lib/extra/calculator.rb", "module Extra; end\n")
    naming = [{ "source" => "lib/**/*.rb", "test" => "test/**/{name}_test.rb" }]
    assert_selects ["test/calculator_test.rb"], predict("naming" => naming)
  end

  def test_only_whitespace_or_comments_in_a_ruby_file_selects_nothing
    edit("lib/sample/calculator.rb") { |s| s.sub("a + b", "a  +  b # sum").sub("module Sample", "# The sample.\nmodule Sample\n") }
    prediction = predict
    assert_selects [], prediction
    assert_match(/whitespace or comments/, prediction.decisions.first.reason)
  end

  def test_any_other_file_the_map_does_not_know_selects_everything
    write("config/settings.yml", "a: 1\n")
    assert_everything(predict, %r{config/settings.yml: not in the map})
  end

  def test_an_unknown_file_matching_unmapped_ok_selects_nothing
    write("NOTES.md", "notes\n")
    assert_selects [], predict
  end

  def test_always_run_is_added_to_every_selection
    edit("lib/sample/formatter.rb") { |s| s.sub("capitalize", "capitalize.itself") }
    prediction = predict("always_run" => ["test/version_test.rb"])
    assert_selects ["test/formatter_test.rb", "test/greeter_test.rb", "test/version_test.rb"], prediction
  end

  def test_changes_committed_since_the_map_count
    edit("lib/sample/formatter.rb") { |s| s.sub("capitalize", "capitalize.itself") }
    commit!(@project, "formatter")
    assert_selects ["test/formatter_test.rb", "test/greeter_test.rb"], predict
  end

  def test_branch_changes_recorded_into_the_map_still_count_against_the_base
    git!(@project, "checkout", "-q", "-b", "feature")
    edit("lib/sample/formatter.rb") { |s| s.sub("capitalize", "capitalize.itself") }
    commit!(@project, "formatter")
    out, status = cli(@project, "record")
    assert status.success?, out

    assert_selects [], predict(base: "HEAD")
    prediction = predict(base: "main")
    assert_selects ["test/formatter_test.rb", "test/greeter_test.rb"], prediction
    assert_match(/on the branch/, prediction.reasons["test/formatter_test.rb"].first)
  end

  def test_an_old_map_warns
    prediction = predict("max_map_age_days" => -1)
    assert_match(/days old/, prediction.warnings.first)
  end

  private

  def assert_everything(prediction, reason)
    assert prediction.everything?, "expected everything, got #{prediction.files.inspect}"
    assert_equal ALL, prediction.files
    assert prediction.everything_reasons.any? { |r| r.match?(reason) }, prediction.everything_reasons.inspect
  end

  def assert_selects(expected, prediction)
    refute prediction.everything?, "unexpected fallback: #{prediction.everything_reasons.inspect}"
    assert_equal expected, prediction.files
  end

  def rewrite_map
    path = config.map_path
    data = JSON.parse(File.read(path))
    yield data
    File.write(path, JSON.generate(data))
  end
end
