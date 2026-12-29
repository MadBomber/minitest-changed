# frozen_string_literal: true

require "test_helper"

class TestRecording < Minitest::Test
  include SampleProject::TestCase

  EXPECTED_TESTS = {
    "test/calculator_test.rb" => ["lib/sample/calculator.rb"],
    "test/formatter_test.rb" => ["lib/sample/formatter.rb"],
    "test/greeter_test.rb" => ["lib/sample/formatter.rb", "lib/sample/greeter.rb"],
    "test/inventory_test.rb" => ["lib/sample/calculator.rb", "lib/sample/inventory.rb", "lib/sample/report.rb"],
    "test/version_test.rb" => []
  }.freeze

  def test_the_map_names_exactly_the_files_each_test_file_used
    assert_equal EXPECTED_TESTS, map.tests
    assert_equal git!(@project, "rev-parse", "HEAD").strip, map.commit
    assert_equal 7, map.metadata["tests"]
  end

  def test_boot_holds_the_lines_run_before_the_first_test_and_no_test_files
    assert_equal [3, 4], map.boot["lib/sample/version.rb"]
    assert_equal [3, 4, 5, 9], map.boot["lib/sample/calculator.rb"], "class and def lines, not method bodies"
    refute map.booted?("lib/sample/report.rb"), "report.rb is loaded lazily by a test"
    assert(map.boot.keys.none? { |file| file.end_with?("_test.rb") })
  end

  def test_the_map_counts_the_tests_of_each_test_file
    assert_equal(
      {
        "test/calculator_test.rb" => 2, "test/formatter_test.rb" => 1, "test/greeter_test.rb" => 1,
        "test/inventory_test.rb" => 2, "test/version_test.rb" => 1
      },
      map.runs
    )
    assert_equal 7, map.total_runs
    assert_equal 3, map.runs_in(%w[test/calculator_test.rb test/greeter_test.rb test/unknown_test.rb])
  end

  # Issue 1: a Mutex is not reentrant, so the inner test used to look like a second thread.
  def test_a_test_that_runs_another_test_inside_itself_is_recorded
    out = add_extras("test/nested_test.rb")

    assert_match(/wrote .*\(6 test files, 8 tests, /, out)
    assert_equal ["lib/sample/calculator.rb"], map.tests["test/nested_test.rb"], "the inner test counts for the outer one"
    assert_equal 1, map.runs["test/nested_test.rb"]
  end

  def test_a_test_run_inside_a_test_in_the_same_thread_is_let_through
    recorder = Minitest::Changed::Recorder.new(config: config, dir: File.join(@tmp, "record"), coverage: FakeCoverage.new)
    test = CalculatorLike.new(:test_x)

    assert_equal :inner, recorder.around(test) { recorder.around(test) { :inner } }
    assert_nil recorder.error
    assert_equal 1, recorder.runs, "only the outer test is a run"
  end

  # Issue 2: inherited tests were credited to the base class's file.
  def test_inherited_tests_are_credited_to_the_file_of_the_class_that_runs_them
    add_extras("lib/sample/shape.rb", "test/support/shape_test.rb", "test/shapes/square_test.rb", "test/shapes/pentagon_test.rb")
    files = %w[test/shapes/pentagon_test.rb test/shapes/square_test.rb test/support/shape_test.rb]

    base = "test/support/shape_test.rb"
    assert_equal ["lib/sample/shape.rb"], map.tests[base]
    # A subclass's run of the inherited method executes the base file too, so a
    # change to the base file selects the subclasses as well.
    (files - [base]).each { |file| assert_equal ["lib/sample/shape.rb", base], map.tests[file], file }
    assert_equal [1, 1, 1], map.runs.values_at(*files)

    edit("lib/sample/shape.rb") { |source| source.sub("a shape with", "a figure with") }
    prediction = predict
    refute prediction.everything?, prediction.everything_reasons.inspect
    assert_equal files, prediction.files, "the base file alone runs none of the inherited tests"
  end

  # Issue 5: a base class's macro defines the test in the subclass, but in a block
  # that is written in the base class's file.
  def test_tests_made_by_a_class_macro_are_credited_to_the_file_that_calls_it
    add_extras("test/support/titled_test.rb", "test/titles/names_test.rb", "test/titles/places_test.rb")
    base = "test/support/titled_test.rb"

    assert_equal [1, 2, nil], map.runs.values_at("test/titles/names_test.rb", "test/titles/places_test.rb", base)
    refute map.tests.key?(base), "the base file has no tests of its own"
    %w[test/titles/names_test.rb test/titles/places_test.rb].each do |file|
      assert_equal ["lib/sample/formatter.rb", base], map.tests[file], file
    end

    edit("lib/sample/formatter.rb") { |source| source.sub("capitalize", "capitalize.itself") }
    assert_equal %w[test/formatter_test.rb test/greeter_test.rb test/titles/names_test.rb test/titles/places_test.rb], predict.files
  end

  def test_a_change_to_the_file_with_the_macro_selects_the_files_that_call_it
    add_extras("test/support/titled_test.rb", "test/titles/names_test.rb", "test/titles/places_test.rb")
    edit("test/support/titled_test.rb") { |source| source.sub("assert_equal expected,", "assert_equal expected.to_s,") }

    assert_equal %w[test/support/titled_test.rb test/titles/names_test.rb test/titles/places_test.rb], predict.files
  end

  def test_deleting_the_file_with_the_macro_selects_the_files_that_call_it
    add_extras("test/support/titled_test.rb", "test/titles/names_test.rb", "test/titles/places_test.rb")
    delete("test/support/titled_test.rb")
    prediction = predict

    assert_equal %w[test/titles/names_test.rb test/titles/places_test.rb], prediction.files
    assert_match(/test file deleted; other tests used it/, prediction.reasons["test/titles/names_test.rb"].first)
  end

  def test_a_class_reopened_in_two_test_files_keeps_each_files_tests_apart
    add_extras("test/reopened/first_test.rb", "test/reopened/second_test.rb")

    assert_equal ["lib/sample/calculator.rb"], map.tests["test/reopened/first_test.rb"]
    assert_equal ["lib/sample/formatter.rb"], map.tests["test/reopened/second_test.rb"]
    assert_equal [1, 1], map.runs.values_at("test/reopened/first_test.rb", "test/reopened/second_test.rb")
  end

  def test_two_recordings_of_one_commit_are_identical
    first = File.read(config.map_path)
    out, status = cli(@project, "record")
    assert status.success?, out

    assert_equal first, File.read(config.map_path)
  end

  def test_recording_beside_simplecov_keeps_both_working
    record_dir = File.join(@tmp, "record")
    coverage_dir = File.join(@tmp, "coverage")
    out, status = run_sample_suite(
      @project, env: { "SAMPLE_SIMPLECOV" => coverage_dir, Minitest::Changed::Recorder::ENV_KEY => record_dir }
    )
    assert status.success?, out

    assert_equal EXPECTED_TESTS, Minitest::Changed::Store.merge(record_dir).tests
    resultset = JSON.parse(File.read(File.join(coverage_dir, ".resultset.json")))
    files = resultset.values.first.fetch("coverage").keys
    assert files.any? { |file| file.end_with?("lib/sample/calculator.rb") }, "SimpleCov still reports coverage"
  end

  def test_a_thread_parallel_run_is_refused
    recorder = Minitest::Changed::Recorder.new(config: config, dir: File.join(@tmp, "record"), coverage: FakeCoverage.new)
    test = CalculatorLike.new(:test_x)
    entered = Queue.new
    release = Queue.new
    worker = Thread.new do
      recorder.around(test) do
        entered << true
        release.pop
      end
    end
    entered.pop
    _out, err = capture_io { recorder.around(test) { :ran } }
    release << true
    worker.join

    assert_match(/parallel/, recorder.error)
    assert_match(/Seen in TestRecording::CalculatorLike#test_x\./, recorder.error, "the message names the test")
    assert_match(/parallel/, err)
    recorder.write
    error = assert_raises(Minitest::Changed::Error) { Minitest::Changed::Store.merge(recorder.dir) }
    assert_match(/recording failed/, error.message)
  end

  def test_merge_refuses_recordings_of_different_commits
    dir = File.join(@tmp, "parts")
    Minitest::Changed::Store.write_part(dir, "metadata" => { "commit" => "a" }, "tests" => {})
    Minitest::Changed::Store.write_part(dir, "metadata" => { "commit" => "b" }, "tests" => {})

    assert_raises(Minitest::Changed::Error) { Minitest::Changed::Store.merge(dir) }
    assert_raises(Minitest::Changed::Error) { Minitest::Changed::Store.merge(File.join(@tmp, "empty")) }
  end

  def test_merge_joins_the_parts_of_several_processes
    dir = File.join(@tmp, "parts")
    meta = { "commit" => "abc", "tests" => 2 }
    Minitest::Changed::Store.write_part(dir, "metadata" => meta, "boot" => { "a.rb" => [3, 1] }, "tests" => { "t1" => ["a.rb"] }, "runs" => { "t1" => 2 })
    Minitest::Changed::Store.write_part(dir, "metadata" => meta, "boot" => { "a.rb" => [2] }, "tests" => { "t1" => ["b.rb"], "t2" => [] }, "runs" => { "t1" => 1, "t2" => 1 })

    merged = Minitest::Changed::Store.merge(dir)
    assert_equal({ "a.rb" => [1, 2, 3] }, merged.boot)
    assert_equal({ "t1" => ["a.rb", "b.rb"], "t2" => [] }, merged.tests)
    assert_equal 4, merged.metadata["tests"]
    assert_equal({ "t1" => 3, "t2" => 1 }, merged.runs)
  end

  def test_a_map_written_before_runs_were_counted_still_loads
    path = File.join(@tmp, "old_map.json")
    File.write(path, JSON.generate("metadata" => { "commit" => "abc" }, "boot" => {}, "tests" => { "t1" => ["a.rb"] }))
    old = Minitest::Changed::Map.load(path)

    assert_equal({}, old.runs)
    assert_equal 0, old.total_runs
    assert_equal ["t1"], old.users("a.rb")
  end

  def test_touched_finds_files_whose_line_counts_grew
    before = { "a.rb" => [nil, 1, 0], "b.rb" => [1] }
    after = { "a.rb" => [nil, 1, 1], "b.rb" => [1], "c.rb" => [0, 2] }

    assert_equal ["a.rb", "c.rb"], Minitest::Changed::Strategies::Coverage.touched(before, after)
  end

  class FakeCoverage
    def start = :existing
    def snapshot = {}
  end

  CalculatorLike = Struct.new(:name) { def test_x; end }
end
