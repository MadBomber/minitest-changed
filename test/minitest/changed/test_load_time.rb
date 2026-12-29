# frozen_string_literal: true

require "test_helper"

# Code that runs when a file loads: the map cannot say which tests depend on it, so
# every line of it has to be a boot line, wherever and whenever the load happened.
class TestLoadTime < Minitest::Test
  include SampleProject::TestCase

  Recorder = Minitest::Changed::Recorder
  BOOT_REASON = /changes a line that ran at boot/

  # Issue 8: coverage counts a statement on one line only.
  def test_every_line_of_a_constant_of_several_lines_is_a_boot_line
    add_extras("lib/sample/motto.rb", "test/motto_shout_test.rb", "test/motto_text_test.rb")

    assert_equal [3, 5, 6, 7, 8, 9, 11, 12, 13, 14, 16], map.boot["lib/sample/motto.rb"]
    assert_equal ["lib/sample/motto.rb"], map.tests["test/motto_shout_test.rb"]
    assert_empty map.tests["test/motto_text_test.rb"], "it reads the constants and runs no line of the file"
  end

  def test_a_change_inside_a_heredoc_constant_selects_everything
    add_extras("lib/sample/motto.rb", "test/motto_shout_test.rb", "test/motto_text_test.rb")
    edit("lib/sample/motto.rb") { |source| source.sub("second line", "another line") }

    assert_selects_everything_for_a_boot_line predict
  end

  def test_a_change_inside_a_hash_constant_selects_everything
    add_extras("lib/sample/motto.rb", "test/motto_shout_test.rb", "test/motto_text_test.rb")
    edit("lib/sample/motto.rb") { |source| source.sub("high: 9", "high: 8") }

    assert_selects_everything_for_a_boot_line predict
  end

  def test_a_change_inside_a_method_beside_the_constants_still_selects_its_tests
    add_extras("lib/sample/motto.rb", "test/motto_shout_test.rb", "test/motto_text_test.rb")
    edit("lib/sample/motto.rb") { |source| source.sub("strip.upcase", "upcase.strip") }
    prediction = predict

    refute prediction.everything?, prediction.everything_reasons.inspect
    assert_equal ["test/motto_shout_test.rb"], prediction.files
  end

  # Issue 7: the file is loaded by whichever of the two tests runs first.
  def test_the_load_time_lines_of_a_file_a_test_loaded_are_boot_lines
    add_extras("lib/sample/late.rb", "test/late_most_test.rb", "test/late_one_test.rb")

    assert_equal [3, 5, 6, 8], map.boot["lib/sample/late.rb"], "module, constant and def lines; not the method body"
    assert_equal ["lib/sample/late.rb"], map.tests["test/late_one_test.rb"], "it ran a method of the file"
    assert_empty map.tests["test/late_most_test.rb"], "it ran no more of the file than the load, if that"
  end

  def test_a_changed_constant_of_a_file_a_test_loaded_selects_everything
    add_extras("lib/sample/late.rb", "test/late_most_test.rb", "test/late_one_test.rb")
    edit("lib/sample/late.rb") { |source| source.sub("MOST = 5", "MOST = 6") }

    assert_selects_everything_for_a_boot_line predict
  end

  def test_the_map_is_the_same_whichever_test_loads_the_file
    add_extras("lib/sample/late.rb", "test/late_most_test.rb", "test/late_one_test.rb")
    maps = [1, 2, 3, 4].map do |seed|
      out, status = cli(@project, "record", "--", *sample_suite("--seed", seed.to_s))
      assert status.success?, out
      File.read(config.map_path)
    end

    assert_equal 1, maps.uniq.size
  end

  def test_the_lazily_loaded_file_of_the_sample_project_has_boot_lines
    assert_equal [3, 5, 6, 10], map.boot["lib/sample/report.rb"]
    assert_includes map.tests["test/inventory_test.rb"], "lib/sample/report.rb"
  end

  def test_a_file_loaded_in_a_test_is_credited_only_beyond_its_load
    loaded = { "lib/sample/report.rb" => [nil, nil, 1, nil, 1, 1, 0, nil, nil, 1, 0, nil, nil, nil] }
    used = { "lib/sample/report.rb" => [nil, nil, 1, nil, 1, 1, 1, nil, nil, 1, 0, nil, nil, nil] }

    [[loaded, []], [used, ["lib/sample/report.rb"]]].each do |after, credited|
      recorder = recorder_with({}, after)
      recorder.around(CalculatorLike.new(:test_x)) { :ran }

      assert_equal [credited], recorder.tests.values.map(&:to_a)
      assert_equal({ "lib/sample/report.rb" => [3, 5, 6, 10] }, recorder.to_h["boot"])
    end
  end

  # Code evaluated under the name of a file that is not there, for one.
  def test_a_loaded_file_that_cannot_be_read_counts_as_load_and_as_use
    recorder = recorder_with({}, { "lib/sample/made_up.rb" => [1, 1] })
    recorder.around(CalculatorLike.new(:test_x)) { :ran }

    assert_equal [["lib/sample/made_up.rb"]], recorder.tests.values.map(&:to_a)
    assert_equal({ "lib/sample/made_up.rb" => [1, 2] }, recorder.to_h["boot"])
  end

  # Issue 6: Ruby empties the line counts of a forked child.
  def test_a_suite_run_in_a_forked_process_keeps_its_boot_lines
    one_process = [map.boot, map.tests]
    add_extras("fork_run.rb")
    out, status = cli(@project, "record", "--", RbConfig.ruby, "-Ilib", "-Itest", "fork_run.rb")
    assert status.success?, out

    assert_equal one_process, [map.boot, map.tests]
    edit("lib/sample/version.rb") { |source| source.sub("1.0.0", "1.0.1") }
    assert_selects_everything_for_a_boot_line predict
  end

  def test_a_forked_process_starts_from_the_lines_its_parent_ran
    parent = { "lib/sample/version.rb" => [nil, nil, 1, 1, nil] }
    child = { "lib/sample/version.rb" => [nil, nil, 0, 0, nil], "lib/sample/greeter.rb" => [nil, nil, 1, 0] }
    recorder = recorder_with(parent, child)
    recorder.before_fork

    boot = in_fork do
      recorder.around(CalculatorLike.new(:test_x)) { :ran }
      recorder.to_h["boot"]
    end

    assert_equal({ "lib/sample/greeter.rb" => [3], "lib/sample/version.rb" => [3, 4] }, boot)
  end

  def test_a_process_that_has_run_tests_hands_down_its_boot_lines_only
    boot = { "lib/sample/version.rb" => [nil, nil, 1, 1, nil] }
    later = { "lib/sample/version.rb" => [nil, nil, 1, 1, nil], "lib/sample/greeter.rb" => [nil, nil, 1, 0] }
    recorder = recorder_with(boot, boot, later)
    recorder.around(CalculatorLike.new(:test_x)) { :ran }

    assert_equal({ "lib/sample/version.rb" => [3, 4] }, recorder.boot_so_far)
  end

  def test_join_puts_two_records_of_lines_together
    assert_equal({ "a.rb" => [1, 2, 3], "b.rb" => [4] }, Recorder.join({ "a.rb" => [3, 1] }, { "a.rb" => [2, 3], "b.rb" => [4] }))
  end

  def test_prepend_once_prepends_a_hook_one_time
    target = Class.new
    hook = Module.new
    2.times { Minitest::Changed.prepend_once(target, hook) }

    assert_equal [hook, target], target.ancestors.first(2)
    assert_equal 1, target.ancestors.count(hook)
  end

  # Gives its snapshots in turn, and the last one from then on.
  class ScriptedCoverage
    def initialize(snapshots) = @snapshots = snapshots
    def start = :existing
    def snapshot = @snapshots.size > 1 ? @snapshots.shift : @snapshots.first
  end

  CalculatorLike = Struct.new(:name) { def test_x; end }

  private

  def recorder_with(*snapshots)
    Recorder.new(config: config, dir: File.join(@tmp, "record"), coverage: ScriptedCoverage.new(snapshots))
  end

  def sample_suite(*options)
    script = 'Dir.glob("test/**/*_test.rb").sort.each { |f| require File.expand_path(f) }'
    [RbConfig.ruby, "-Ilib", "-Itest", "-e", script, "--", *options]
  end

  # Runs the block in a forked copy of this process and returns what it gave, through JSON.
  def in_fork
    reader, writer = IO.pipe
    child = fork do
      reader.close
      writer.write(JSON.generate(yield))
      writer.close
      exit!(0)
    end
    writer.close
    Process.wait(child)
    JSON.parse(reader.read)
  ensure
    reader.close
  end

  def assert_selects_everything_for_a_boot_line(prediction)
    assert prediction.everything?, prediction.files.inspect
    assert_match BOOT_REASON, prediction.everything_reasons.first
  end
end
