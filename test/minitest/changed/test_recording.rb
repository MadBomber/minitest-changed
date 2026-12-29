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
    Minitest::Changed::Store.write_part(dir, "metadata" => meta, "boot" => { "a.rb" => [3, 1] }, "tests" => { "t1" => ["a.rb"] })
    Minitest::Changed::Store.write_part(dir, "metadata" => meta, "boot" => { "a.rb" => [2] }, "tests" => { "t1" => ["b.rb"], "t2" => [] })

    merged = Minitest::Changed::Store.merge(dir)
    assert_equal({ "a.rb" => [1, 2, 3] }, merged.boot)
    assert_equal({ "t1" => ["a.rb", "b.rb"], "t2" => [] }, merged.tests)
    assert_equal 4, merged.metadata["tests"]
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
