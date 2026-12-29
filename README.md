# minitest-changed

Run only the Minitest test files a change can affect.

`minitest-changed` records, during one full run of the suite, which project files
each test file executes. Later it compares a git diff with that record (the
*map*) and selects the test files the change can affect. When a change cannot be
explained by the map, it selects the whole suite.

It is meant for the loop of working on a branch. It does not replace the full
run before a merge; the `compare` command measures how far the selection can be
trusted.

The idea comes from [crystalball](https://github.com/toptal/crystalball), which
does this for RSpec.

## Status

Version 0.0.1 is the first release, on
[RubyGems](https://rubygems.org/gems/minitest-changed). Recording, prediction and the six
commands below are implemented and tested against a small sample project, on
Minitest 5 and Minitest 6. The gem has not yet been measured on a large suite,
so this README makes no claim about how much time it saves. `replay` and
`compare` are the tools for measuring that on your own project.

## Requirements

- Ruby 3.2 or later
- Minitest 5.16 or later, below 7
- A git repository

## Installation

Add the gem to the test group of the project's Gemfile:

```ruby
group :test do
  gem "minitest-changed"
end
```

Then require it at the top of `test/test_helper.rb`, before the project's own
code is loaded:

```ruby
require "minitest/changed"
require_relative "../lib/my_project"
require "minitest/autorun"
```

The position matters. Recording uses Ruby's line coverage, and coverage only
counts files loaded after it starts. If SimpleCov is in use, start SimpleCov
first; the gem then uses the coverage SimpleCov started and both keep working.

When recording is off, requiring the gem changes nothing about a test run.

Keep the map's directory out of git. The default location is
`tmp/minitest-changed/`, so `tmp/` must be in `.gitignore`. An untracked map that
git does not ignore counts as a changed file the map cannot explain, and every
prediction then selects everything.

## Quick start

```console
$ minitest-changed record
7 runs, 7 assertions, 0 failures, 0 errors, 0 skips
minitest-changed: wrote tmp/minitest-changed/map.json (5 test files, 7 tests, commit b1f8d7dfdf54)

  ... edit lib/sample/calculator.rb, add NOTES.md ...

$ minitest-changed predict --format explain
map:     tmp/minitest-changed/map.json (commit b1f8d7dfdf54, 0.0 days old)
base:    main
changed: 2 files

  A NOTES.md -> nothing: matches unmapped_ok
  M lib/sample/calculator.rb -> 2 test files: the tests used it

selected 2 of 5 test files:
  test/calculator_test.rb  (lib/sample/calculator.rb: the tests used it)
  test/inventory_test.rb  (lib/sample/calculator.rb: the tests used it)

$ minitest-changed run
minitest-changed: running 2 of 5 test files
```

## Commands

```
minitest-changed [-C DIR] [-c FILE] COMMAND [options]
```

`-C DIR` sets the project root (default: the current directory). `-c FILE` names
the configuration file (default: `.minitest-changed.yml` in the root). Every
command has its own `--help`.

| Command | What it does |
|---|---|
| `record [-- COMMAND...]` | Runs `record_command` (or COMMAND) with recording on, then merges the recordings into the map. |
| `merge [--dir DIR] [--out PATH]` | Merges the recordings in the record directory into the map. Use it when the recording run was started by hand or by several processes. |
| `predict [--format files\|explain\|json] [--base BRANCH]` | Prints the selected test files, one per line. `explain` adds the rule that decided each changed file; `json` gives the same as data. |
| `run [--dry-run] [--base BRANCH]` | Runs the selected test files with `run_command`, or `full_command` when everything is selected. `--dry-run` prints the command instead. |
| `compare [--failures FILE] [--run] [TEST_FILE...]` | Compares the test files that failed in a full run with the prediction. A failing file the prediction did not select is an *escape*. |
| `replay [-n N] [--base BRANCH] [--all-commits \| --branch-commits] [--format text\|json]` | Predicts each of the last N merges into the base branch, or of its commits, with the current map. |

Exit status: `run` returns 0 when the tests pass or nothing was selected, 1 when
they fail. `compare` returns 1 when there is an escape. `record` returns 1 when
the recording run failed. Any command returns 1 on an error such as a missing
map for `replay` or an unknown setting.

### Recording

`record` sets `MINITEST_CHANGED_RECORD` to the record directory and runs the
suite. To record by hand:

```console
$ MINITEST_CHANGED_RECORD=tmp/minitest-changed/record bundle exec rake test
$ minitest-changed merge
```

Each process writes its own part file, so a suite that runs in forked workers
can be recorded; `merge` joins the parts. `merge` refuses parts that name
different commits. Ruby empties the line counts of a forked child, so the
recorder notes the lines run so far before each fork and every worker starts
from them: a map recorded in workers has the boot lines of a map recorded in
one process.

A run in which tests execute at the same time in threads cannot be recorded,
because coverage is counted per process. The recorder detects this, reports it,
and no map is written. Record with `MT_CPU=1` and without `parallelize_me!`.

A test that runs another test inside itself, in the same thread, is recorded.
What the inner test executes counts for the outer one.

A test belongs to a file its class is written in, which is not always the file
the test method is written in. A method inherited from a base class or from a
module of shared tests, and a method a base class's macro defines in a
subclass, are both written in the base class's file, and that file run alone
runs neither. They are credited to the subclass's file. So a base class may
live in a file that matches `test_globs`: a change to code its tests use
selects every file with a subclass, and so does a change to the base class's
file itself.

To know where a class is written, the recorder watches which files open each
test class from the moment recording starts. That is one more reason to
require `minitest/changed` at the top of `test_helper.rb`, before the test
files load. A class reopened in several test files keeps each file's tests
with that file.

A file may be loaded in the middle of the run, by the first test that names
one of its constants (`autoload`, Zeitwerk without eager loading, a `require`
inside a method). Which test that is depends on the order of the run, so the
load does not count as that test using the file. The lines of the file that
ran in that test and are outside every method body go to `boot`. The test is
credited with the file only if it also ran a line inside a method or a block.

Two recordings of the same commit produce the same map, byte for byte, when
the same code runs in each test whatever the order of the run. Code that runs
once per process inside a method, such as a memoized value, is credited to
whichever test ran it first, and that can differ between two recordings.

### The map

The map is a JSON file with four parts:

- `metadata`: the commit it describes, that commit's time, the Ruby and Minitest
  versions, and the number of tests run.
- `boot`: for each project file, the lines that ran when the file was loaded
  (requires, class bodies, constants): the lines that ran before the first
  test started, and the load-time lines of a file a test loaded. A statement
  written over several lines, such as a heredoc or a long array, is there with
  all its lines.
- `tests`: for each test file, the project files its tests executed.
- `runs`: for each test file, the number of tests it ran. `replay` uses it to
  weigh a selection by tests. A map recorded by version 0.0.1 has no `runs`;
  it still works, without that figure.

Prediction diffs from the map's commit to the working tree, so edits made since
the recording count whether or not they are committed. The selection grows as
the map ages and never shrinks. `predict` warns when the map is older than
`max_map_age_days`.

### Comparing and replaying

`compare --run` runs `full_command` with `MINITEST_CHANGED_FAILURES` set, which
makes the gem write the failing test files to a JSON list, then checks them
against the prediction:

```console
$ minitest-changed compare --run
selected: 2 of 5 test files
failing:  2 test files
  selected test/calculator_test.rb
  selected test/inventory_test.rb
escapes:  0
```

The failing files can also come from a file (`--failures`, a JSON list or one
path per line) or from the arguments. When the prediction selects everything,
nothing can escape.

`replay` predicts past commits with the current map, each against its first
parent. Which commits is a choice of three:

| Option | Commits replayed |
|---|---|
| none | the merges on the first-parent line of the base branch |
| `--all-commits` | every commit on that first-parent line |
| `--branch-commits` | every commit reachable from the base branch that is not a merge |

On a base branch that receives its work as merged pull requests, nearly every
first-parent commit is a merge, so the first two give almost the same rows. A
merge is also the coarsest unit: it changes many files, and one of them often
selects everything. `--branch-commits` replays the commits made on the
branches, which is closer to how the gem is used.

Each row shows the number of changed files and the selection. The summary
gives:

- `median_share`: the median share of the test files selected;
- `median_test_share`: the same, weighted by the number of tests each test
  file ran when the map was recorded;
- `fallbacks` and `fallback_rate`: how often everything was selected;
- `fallback_reasons` and `fallback_files`: for those fallbacks, a tally of
  the rule that caused each and of the first file it applied to.

The two tallies show which `rules`, `naming` and `unmapped_ok` entries a
project still needs: a file that keeps appearing there is one the map cannot
explain.

Replay uses the current map for every commit, so the boot-line check is
approximate for older commits.

## Prediction rules

A prediction selects everything, without looking at single files, when:

| Condition | Selection |
|---|---|
| There is no map, the map names no commit, the project is not a git repository, or git does not know the map's commit | everything |
| More files changed than `max_changed_files` | everything |

Otherwise each changed file is decided by the first rule that matches:

| # | The changed file | Selection |
|---|---|---|
| 1 | matches `full_suite_on` (under its new or old name) | everything |
| 2 | is a test file | that file, if it still exists, and the test files that ran its code |
| 3 | is a modified `.rb` file whose change is only whitespace or comments | nothing |
| 4 | has a change that touches a line that ran at boot | everything |
| 5 | matches a declared rule, or was used by tests in the map | the rule's test files and the test files that used it |
| 6 | is new or renamed and matches a `naming` rule | the test files the rule names |
| 7 | ran at boot, but the change touches no boot line and no test used the file | nothing |
| 8 | matches `unmapped_ok` | nothing |
| 9 | is anything else | everything |

The test files in `always_run` are added to every selection.

Notes on the rules:

- **Rule 3** compares the syntax trees of the old and new file. A change to a
  magic comment such as `frozen_string_literal`, and any change to a file that
  uses `__LINE__` or `__END__`, counts as a real change.
- **Rule 4** exists because a line that runs at load time runs once, so the map
  cannot say which tests depend on it. Code inserted next to a boot line counts
  as touching it. Deleting a file that ran at boot matches this rule too.
  Coverage counts a statement on one of its lines only; the recorder reads the
  file with Prism and takes every line of a statement that ran. The body of a
  method, of a block or of a lambda written over several lines is not part of
  the statement around it: its lines are boot lines only if they ran at load.
- **Rule 9** is the safety net. A file the map has never seen, which no setting
  explains, selects the whole suite.

**Branch changes.** With a base branch, files the branch changed since its merge
base that are unchanged since the map's commit are included too. This covers a
map recorded on the branch itself. Such a file selects the test files that used it,
and itself if it is a test file.

The base branch is `--base`, then `base_branch`, then `origin/HEAD`, then a
local `main` or `master`.

## Configuration

Settings live in `.minitest-changed.yml` in the project root. Every setting is
optional. An unknown setting is an error. Globs are matched against paths
relative to the root; `**` crosses directories and dotfiles match.

| Setting | Default | Meaning |
|---|---|---|
| `test_globs` | `test/**/*_test.rb`, `test/**/test_*.rb` | Which files are test files. |
| `test_exclude` | `**/test_helper.rb`, `test/fixtures/**` | Files the globs match that are not test files. |
| `base_branch` | none | The branch a feature branch is compared with. |
| `map` | `tmp/minitest-changed/map.json` | Where the map is written and read. |
| `record_dir` | `tmp/minitest-changed/record` | Where recording processes write their parts. |
| `record_exclude` | `vendor/**`, `tmp/**`, `.bundle/**` | Project files left out of the map. |
| `full_suite_on` | `Gemfile`, `Gemfile.lock`, `*.gemspec`, `.minitest-changed.yml`, `test/test_helper.rb`, `db/migrate/**`, `db/schema.rb`, `db/structure.sql` | Files whose change selects everything. |
| `always_run` | none | Test files added to every selection. |
| `unmapped_ok` | `**/*.md`, `LICENSE*`, `.gitignore` | Files the map does not know whose change selects nothing. |
| `max_changed_files` | `200` | Above this many changed files, everything is selected. |
| `max_map_age_days` | `14` | Above this age, `predict` warns. |
| `rules` | none | Declared dependencies; see below. |
| `naming` | none | Where the tests of a new source file are; see below. |
| `record_command` | `bundle exec rake test` | The command `record` runs. |
| `full_command` | `bundle exec rake test` | The command for the whole suite. |
| `run_command` | a `bundle exec ruby -Itest -Ilib` command that requires each file | The command for a selection. `{files}` is replaced by the selected files; without it they are appended. |

Setting a list replaces the default list; it does not add to it.

### Declared rules

Coverage sees only Ruby code that runs in the test process. A test that reads a
data file, renders a template, starts a subprocess or drives a browser depends
on files the map does not hold. Declare those:

```yaml
rules:
  - files: ["data/**", "config/locales/**"]
    tests: ["test/greeter_test.rb"]
  - files: "app/javascript/**"
    tests: ["test/system/**/*_test.rb"]
```

### Naming rules

A new source file is not in the map. A naming rule says which test files belong
to it; `{name}` is the file's base name without its extension:

```yaml
naming:
  - source: "lib/**/*.rb"
    test: "test/**/{name}_test.rb"
```

A new file that matches no naming rule falls through to rule 9 and selects
everything.

## Limits

- **Selection is by test file.** A test file is selected whole; there is no
  selection of single test methods.
- **Only executed Ruby is recorded.** File reads, subprocesses and browser
  JavaScript leave no trace. Without a declared rule, a change to such a file
  either selects everything (rule 9) or, if it matches `unmapped_ok`, nothing.
  The second case is how a failure can escape.
- **Load-time code costs selectivity.** Changes to constants, class bodies and
  other lines that run at boot select everything. A `def` line runs at boot too,
  so a method written on one line (`def name = ...`) is a boot line as a whole,
  and editing its body selects everything.
- **Running the gem on its own code needs two things.** Coverage must start
  before the gem's files load, and the gem's own tests must not pass the
  recording switch on to subprocesses. `test/test_helper.rb` and
  `.minitest-changed.yml` in this repository show both.
- **The map describes one commit.** It stays safe as it ages, but selects more.
  Record again regularly, for example in a nightly full run, and share the map
  as a build artifact instead of committing it.

## Development

Run `bundle install`, then `bundle exec rake test`. The tests copy the sample
project in `test/fixtures/sample` into scratch git repositories and run it in
subprocesses.

To run the tests on Minitest 5:

```console
$ BUNDLE_GEMFILE=gemfiles/minitest5.gemfile bundle exec rake test
```

The quality gates (tests, RuboCop, Reek, Flog, Flay, typos and others) run
through [asgard](https://github.com/MadBomber/asgard) with the shared task files
from the sibling `dev` repository:

```console
$ asgard quality
```

## Contributing

Bug reports and pull requests are welcome on GitHub at
https://github.com/MadBomber/minitest-changed.

## License

The gem is available as open source under the terms of the
[MIT License](https://opensource.org/licenses/MIT).
