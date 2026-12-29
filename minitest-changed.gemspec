# frozen_string_literal: true

require_relative "lib/minitest/changed/version"

Gem::Specification.new do |spec|
  spec.name = "minitest-changed"
  spec.version = Minitest::Changed::VERSION
  spec.authors = ["Dewayne VanHoozer"]
  spec.email = ["dewayne@vanhoozer.me"]

  spec.summary = "Run only the Minitest test files a change can affect."
  spec.description = <<~DESC
    Records which project files each Minitest test file uses, then compares a
    git diff with that record to select the test files a change can affect.
    When a change cannot be explained by the record, it selects the whole suite.
  DESC
  spec.homepage = "https://github.com/MadBomber/minitest-changed"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2.0"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"

  gemspec = File.basename(__FILE__)
  spec.files = IO.popen(%w[git ls-files -z], chdir: __dir__, err: IO::NULL) do |ls|
    ls.readlines("\x0", chomp: true).reject do |f|
      (f == gemspec) ||
        f.start_with?(*%w[gemfiles/ Gemfile .gitignore test/ plan.svg .envrc .loki .reek.yml .rubocop.yml .minitest-changed.yml])
    end
  end
  spec.bindir = "bin"
  spec.executables = spec.files.grep(%r{\Abin/}) { |f| File.basename(f) }
  spec.require_paths = ["lib"]

  spec.add_dependency "minitest", ">= 5.16", "< 7"
  spec.add_dependency "prism", ">= 0.19" # a default gem from Ruby 3.3
end
