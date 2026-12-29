# frozen_string_literal: true

require "test_helper"

class TestChanged < Minitest::Test
  include SampleProject::TestCase

  def test_it_has_a_version_number
    refute_nil Minitest::Changed::VERSION
  end

  def test_the_sample_project_runs_the_same_with_the_gem_loaded_and_recording_off
    with_gem, status = run_sample_suite(@project)
    assert status.success?, with_gem
    without_gem, status = run_sample_suite(@project, env: { "SAMPLE_WITHOUT_GEM" => "1" })
    assert status.success?, without_gem

    assert_equal normalize(without_gem), normalize(with_gem)
  end

  def test_requiring_the_gem_registers_the_plugin_once
    assert_equal 1, Minitest.extensions.count("changed")
    assert_respond_to Minitest, :plugin_changed_init
  end

  def test_register_plugin_adds_the_name_once_on_minitest_6
    extensions = Minitest::Changed.register_plugin([], minitest_version: "6.1.0")
    Minitest::Changed.register_plugin(extensions, minitest_version: "6.1.0")

    assert_equal ["changed"], extensions
  end

  def test_register_plugin_leaves_the_name_to_minitest_5
    assert_empty Minitest::Changed.register_plugin([], minitest_version: "5.27.0")
  end

  private

  def normalize(output) = output.gsub(/[\d.]+(s| runs\/s| assertions\/s)/, "N\\1")
end
