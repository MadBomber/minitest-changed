# frozen_string_literal: true

# When this gem records its own suite, coverage has to be running before the gem's
# own files load, or the map would hold none of them. The gem then uses this coverage.
unless ENV.fetch("MINITEST_CHANGED_RECORD", "").empty?
  require "coverage"
  Coverage.start(lines: true) unless Coverage.running?
end

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "minitest/changed"
require "minitest/changed/cli"

require "fileutils"
require "open3"
require "tmpdir"
require "json"
require "minitest/autorun"

# Builds scratch copies of test/fixtures/sample as git repositories and runs them in subprocesses.
module SampleProject
  GEM_ROOT = File.expand_path("..", __dir__)
  FIXTURE = File.join(GEM_ROOT, "test/fixtures/sample")
  EXTRAS = File.join(GEM_ROOT, "test/fixtures/extras")
  EXE = File.join(GEM_ROOT, "bin/minitest-changed")
  GIT_IDENTITY = ["-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false"].freeze

  # The fixture project as a git repository with one commit and a recorded map, built once.
  def self.recorded
    @recorded ||= begin
      dir = File.join(Dir.mktmpdir("minitest-changed-template"), "sample")
      FileUtils.cp_r(FIXTURE, dir)
      Helpers.git!(dir, "init", "-q", "-b", "main")
      Helpers.commit!(dir, "initial")
      out, status = Helpers.cli(dir, "record")
      raise "recording the sample project failed:\n#{out}" unless status.success?

      Minitest.after_run { FileUtils.rm_rf(File.dirname(dir)) }
      dir
    end
  end

  module Helpers
    module_function

    # For every subprocess. The two switches are cleared so that, when this gem's own
    # suite is being recorded or compared, the sample project's runs do not write into
    # this gem's record directory or failure log.
    def env
      {
        "RUBYLIB" => File.join(GEM_ROOT, "lib"),
        "MT_CPU" => "1",
        Minitest::Changed::Recorder::ENV_KEY => nil,
        Minitest::Changed::FailureLog::ENV_KEY => nil
      }
    end

    def sh(dir, *command, env: {})
      Open3.capture2e(Helpers.env.merge(env), *command, chdir: dir)
    end

    def git!(dir, *args)
      out, status = Open3.capture2e("git", *GIT_IDENTITY, *args, chdir: dir)
      raise "git #{args.join(" ")} failed: #{out}" unless status.success?

      out
    end

    def commit!(dir, message)
      git!(dir, "add", "-A")
      git!(dir, "commit", "-q", "--allow-empty", "-m", message)
      git!(dir, "rev-parse", "HEAD").strip
    end

    def cli(dir, *, env: {})
      sh(dir, RbConfig.ruby, EXE, *, env: env)
    end

    # Runs the sample project's suite directly, as the project would without the CLI.
    def run_sample_suite(dir, env: {}, seed: 42)
      script = 'Dir.glob("test/**/*_test.rb").sort.each { |f| require File.expand_path(f) }'
      sh(dir, RbConfig.ruby, "-Ilib", "-Itest", "-e", script, "--", "--seed", seed.to_s, env: env)
    end
  end

  # Gives each test its own copy of the recorded sample project.
  module TestCase
    include Helpers

    def setup
      super
      @tmp = Dir.mktmpdir("minitest-changed")
      @project = File.join(@tmp, "sample")
      FileUtils.cp_r(SampleProject.recorded, @project)
    end

    def teardown
      FileUtils.rm_rf(@tmp)
      super
    end

    def write(path, content)
      full = File.join(@project, path)
      FileUtils.mkdir_p(File.dirname(full))
      File.write(full, content)
    end

    def edit(path)
      full = File.join(@project, path)
      File.write(full, yield(File.read(full)))
    end

    def delete(path) = File.delete(File.join(@project, path))

    # Copies files from test/fixtures/extras into the project, commits them and records
    # a new map. Returns what `record` printed.
    def add_extras(*paths)
      paths.each { |path| write(path, File.read(File.join(SampleProject::EXTRAS, path))) }
      commit!(@project, "extras")
      out, status = cli(@project, "record")
      assert status.success?, out
      out
    end

    def config(settings = {})
      base = Minitest::Changed::Config.load(@project)
      Minitest::Changed::Config.new(root: @project, settings: base.settings.merge(settings), path: base.path)
    end

    # A configuration file outside the project, so writing it is not itself a change:
    # the project's own settings with `settings` over them. Returns its path, for `-c`.
    def alternate_config(settings)
      path = File.join(@tmp, "alternate.yml")
      File.write(path, YAML.dump(YAML.safe_load_file(config.path).merge(settings)))
      path
    end

    def predict(base: nil, **settings) = Minitest::Changed.predict(config(settings), base: base)

    def map = Minitest::Changed::Map.load(config.map_path)
  end
end
