# frozen_string_literal: true

require "test_helper"

class TestConfig < Minitest::Test
  Config = Minitest::Changed::Config

  def config(settings = {}) = Config.new(root: Dir.pwd, settings: settings)

  def test_a_trailing_double_star_matches_at_any_depth
    assert config.match?("vendor/**", "vendor/a.rb")
    assert config.match?("vendor/**", "vendor/bundle/ruby/a.rb")
    refute config.match?("vendor/**", "lib/vendor/a.rb")
  end

  def test_expand_glob_changes_only_a_trailing_double_star
    assert_equal "data/**/*", Config.expand_glob("data/**")
    assert_equal "data/**/*.yml", Config.expand_glob("data/**/*.yml")
    assert_equal "*.gemspec", Config.expand_glob("*.gemspec")
  end

  def test_the_defaults_leave_out_nested_fixtures_and_vendored_files
    refute config.test_file?("test/fixtures/sample/test/calculator_test.rb")
    assert config.test_file?("test/models/user_test.rb")
    assert config.record_excluded?("vendor/bundle/ruby/4.1.0/gems/a/lib/a.rb")
    assert config.full_suite?("db/migrate/20260101000000_create_users.rb")
  end

  def test_declared_rules_match_nested_files
    settings = { "test_globs" => ["test/minitest/test_changed.rb"], "rules" => [{ "files" => "data/**", "tests" => ["test/**"] }] }

    assert_equal ["test/minitest/test_changed.rb"], config(settings).declared_tests("data/a/b/greeting.txt")
  end

  def test_an_unknown_setting_is_an_error
    error = assert_raises(Minitest::Changed::Error) { config("nope" => 1) }
    assert_match(/unknown setting\(s\).*nope/, error.message)
  end
end
