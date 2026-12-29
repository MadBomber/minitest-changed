# frozen_string_literal: true

if ENV["SAMPLE_SIMPLECOV"]
  require "simplecov"
  SimpleCov.start { coverage_dir ENV["SAMPLE_SIMPLECOV"] }
end
require "minitest/changed" unless ENV["SAMPLE_WITHOUT_GEM"]
require_relative "../lib/sample"
require "minitest/autorun"
