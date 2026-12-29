# Plan: test selection for Minitest, after crystalball

Written 2026-12-28, before any code. Updated the same day after Phases 1 to 4
were built.

**Where it stands.** The owner chose to build (choice C in section 4) under the
name `minitest-changed`. Phases 1 to 4 are built and their tests pass on
Minitest 5 and Minitest 6. Phase 5 has not started. Version 0.0.1, nothing
released. Section 7 has the status of each phase and section 10 lists what is
left. `README.md` describes the gem as built; where it and this plan differ,
the README is right.

## 1. What the gem is for

Run only the test files a change can affect, instead of the whole suite, while
working on a branch. The whole suite still runs before a merge.

The idea is crystalball's: record once which source files each test uses, then
compare a git diff with that record.

![Record, merge, predict, run, compare](plan.svg)

## 2. Read this first: two things found while planning

**The directory and the gem are named `miniteset-crystalball`.** That is a
misspelling of "minitest". It is in the directory name, the gemspec, the module
(`Miniteset::Crystalball`) and every generated file.

**The correct name is taken, by a gem that already does this.**
`minitest-crystalball` 0.1.0 was published on RubyGems on 2026-12-08 by another
author (`jonasporto/minitest-crystalball`, MIT, depends only on `minitest >= 5.16`).

| | State on 2026-12-28 |
|---|---|
| Age | repository created 2026-11-03, 25 commits, one release |
| Use | 424 downloads, 0 stars, 0 open issues |
| Scope | wider than the original crystalball: coverage per test, Rails views and tables, translation keys, files read, data files, new files, method-level selection, a compare and a ledger command |
| Future | its README says the author is working on a successor ("flows-affected"), so this gem may not be maintained |

I read its README and file list only. I did not install it, run it or read its
code.

So the first step of this plan was a decision, not code (Phase 0).

**Outcome.** The gem was renamed `minitest-changed` (module
`Minitest::Changed`) and the misspelling is gone from every file. The existing
gem was not adopted.

## 3. What exists

| Gem | Test framework | State |
|---|---|---|
| `crystalball` (Toptal) | RSpec only | 0.7.0, July 2019; last code commit October 2020 |
| `gitlab-crystalball` (GitLab's fork) | RSpec only | 1.1.3, March 2026; maintained; Ruby above 3.1 |
| `minitest-crystalball` (jonasporto) | Minitest | 0.1.0, December 2026; see section 2 |

How crystalball works, for whoever implements this:

- **Map generation.** RSpec hooks around each example. Strategies add file
  paths to the example's entry: `CoverageStrategy` (snapshot of Ruby's
  `Coverage.peek_result` before and after, files whose line counts changed),
  `DescribedClassStrategy` (where the described class and its ancestors are
  defined), `AllocatedObjectsStrategy` (where the classes of created objects are
  defined).
- **Prediction.** Strategies over a source diff: `ModifiedExecutionPaths` (specs
  whose recorded files are in the diff), `ModifiedSpecs` (changed spec files, no
  map needed), `ModifiedSupportSpecs` (whole spec files using a changed file
  under `spec/support`).
- **Running.** A `crystalball` command and a `crystalball.yml` with the map
  path, a map expiry and a limit on the number of examples.

Its weak points, which a new design must answer:

- A map goes stale: a new source file or a new call path is unknown until the
  next full run.
- Coverage sees only Ruby lines that execute during a test. It does not see
  data files, recordings, templates, JavaScript, lock files, or a class body
  that ran once when the class was first loaded.
- An unknown change selects nothing, so a wrong map fails silently.

## 4. Phase 0: decide before building (about one day)

**Status: no result recorded.** Choice C was taken. No measurement of
`minitest-crystalball` on HTMseek is recorded in this repository, so Phase 5
has no earlier result to compare with unless one is added here.

1. **Try the existing gem on a real suite.** HTMseek is the candidate: Minitest,
   about 2,400 runs, 3 to 5 minutes, with recordings under `test/recordings`,
   JavaScript tests, browser tests, and two plugin sets
   (`HTMSEEK_PLUGINS`). Record a map, then replay it against the last 50 merges
   into `develop`. Measure:
   - the share of test files selected per merge (median);
   - how often it falls back to everything, and why;
   - escapes: tests that failed in a full run and were not selected;
   - what recording costs in run time.
2. **Read its code** for quality and for how hard it would be to maintain a
   fork: about 20 files under `lib/`.
3. **Choose one:**

| Choice | When it is right | Cost |
|---|---|---|
| A. Use `minitest-crystalball` as it is | it works on HTMseek and the gaps are small | none; a risk if the author drops it |
| B. Contribute to it or fork it | it mostly works; the gaps are few and specific | small; MIT allows a fork |
| C. Build this gem | it does not fit, or you want your own design and control | Phases 1 to 5 below, about two weeks of builder time |

My recommendation is to do Phase 0 and expect A or B. Build (C) only if the
trial shows a real gap. Sections 5 to 8 are the plan for C.

## 5. Decisions for the owner (needed before Phase 1)

**Decided:** the name is `minitest-changed`; nothing is published; the unit of
selection is the test file; Rails extras are left out. One more decision was
made while building: executables live in `bin/`, there is no `exe/` directory,
and the scaffold's `bin/console` and `bin/setup` were deleted.

1. **The name.** `minitest-crystalball` cannot be published. Candidates that
   were free on RubyGems on 2026-12-28: `minitest-foresight`,
   `minitest-changed`. Whatever is chosen, the directory, gemspec, module and
   file paths are renamed in one step before any code, and the misspelling goes.
   The module should sit under `Minitest::` so the file layout matches Minitest's
   plugin convention (`lib/minitest/<name>_plugin.rb`).
2. **Publish or keep private.** The plan assumes no release until you say so.
3. **Unit of selection.** The plan uses the test file, as you described. Class
   or method level is left out (section 9).
4. **Rails extras** (views, tables, translation keys). Left out of the first
   version; declared rules in the configuration cover them coarsely.

## 6. Design

### Principles

- **When in doubt, select more.** A change the map cannot explain selects the
  whole suite. Selecting too much costs minutes; selecting too little hides a
  failure.
- **Standard library only.** `coverage`, `json`, `yaml`, `optparse`, and `git`
  through `Open3`. The only runtime dependency is `minitest`.
- **Minitest 5.16 and 6.** Minitest 6 no longer loads plugins by itself: the
  project requires the gem in its `test_helper.rb`, and the gem adds its name
  to `Minitest.extensions` (`Minitest::Changed.register_plugin`). Minitest 5
  finds `lib/minitest/changed_plugin.rb` and registers it itself, so there the
  gem does not add its name a second time.
- **Ruby 3.2 or newer**, as the generated gemspec says.
- **Every method testable alone.** Recording, diffing and predicting are plain
  objects that take data and return data; only thin edges touch Minitest, git
  and the file system.

### Parts

The table is the original design. As built, it differs in these ways:

- The recording switch is `MINITEST_CHANGED_RECORD=<dir>` and the configuration
  file is `.minitest-changed.yml`.
- `Recorder` wraps `Minitest::Test#run`, not `before_setup` and
  `after_teardown`.
- `Boot` is not a class of its own. The recorder takes the boot lines from the
  first snapshot, and they are a section of the map.
- `Strategies::FileReads` is not built (Phase 5). Declared rules cover data
  files until then.
- `Diff` starts from the map's commit, and adds the files a branch changed
  since its merge base that are unchanged since the map.
- Parts added while building: `Map` (the map file), `Prediction` (the result
  and its reasons), `RubySource` (the whitespace-and-comments check), `Git` and
  `Paths` (the edges), `FailureLog` (the reporter `compare --run` reads, on
  `MINITEST_CHANGED_FAILURES`), and `Replay`.
- `record` is a command that runs the suite and merges, not only help text.
- `WorkingTree` (the prediction for the working tree, with the checks that the
  map can be trusted) and `Comparison` (failures against a prediction) were
  split out when the code was brought through the quality gates.

`asgard quality` passes: tests, RuboCop, Reek, Flog, Flay, typos, Bundler
Audit and Exhale. `.rubocop.yml` and `.reek.yml` hold the settings, each
exception with its reason.

| Part | Does | Notes |
|---|---|---|
| `Recorder` | A module prepended to `Minitest::Test`: snapshot before `before_setup`, diff after `after_teardown`, add the changed files to the entry of the test's file | Active only when `CRYSTALBALL_RECORD=<dir>` is set; no cost otherwise |
| `Strategies::Coverage` | Files whose executed lines changed during the test | `Coverage.peek_result`; must work beside SimpleCov, so it never calls `Coverage.result` |
| `Strategies::FileReads` | Project files opened for reading during the test (recordings, fixtures, YAML) | Wraps `File.open`, `File.read`, `IO.read` while recording; first version may be limited to configured globs |
| `Boot` | Files and lines that ran before the first test | A change to one of them selects everything |
| `Store` | One JSON file per process in the record directory; `merge` joins them into one map with the recorded commit | Process-based parallel runs work; thread-based parallel runs are refused with a clear message, because `Coverage` is per process |
| `Diff` | Changed, added, deleted and renamed files between the merge base of a base branch and the working tree, untracked files included | `git` through `Open3`; no gem |
| `Predictor` | Rules in order, first match wins (table below) | Returns the test files and, for each, the reason |
| `CLI` | `record` help, `merge`, `predict`, `run`, `compare`, `replay` | `predict --format files\|explain\|json` |
| `Config` | `.crystalball.yml` | test globs, base branch, full-suite globs, always-run globs, declared rules |

### Prediction rules

This is the table as planned. The rules as built, in the order they are
applied, are in the README; `test/minitest/changed/test_predictor.rb` has one
test for each. Two rules were added: a file that ran at boot whose change
touches no boot line and that no test used selects nothing, and files a branch
changed before the map was recorded select the tests that used them.

| Change | Selected |
|---|---|
| The map is missing, names no commit, or git cannot find its commit | everything |
| A file matching `full_suite_on` (`Gemfile.lock`, `test/test_helper.rb`, migrations, the configuration itself) | everything |
| More than `max_changed_files` files | everything |
| A file executed during boot, on a line that ran at boot | everything |
| A test file, changed or new | that file |
| A file matching a declared rule (`glob → test files`) | the listed test files |
| A source file in the map | the test files that executed or read it |
| A deleted source file in the map | the test files that used it |
| A new source file under a declared naming rule (`lib/a/b.rb → test/**/b_test.rb`) | the matching test file, if it exists |
| Whitespace or comments only in a Ruby file | nothing |
| Any other file the map does not know | everything, unless it matches `unmapped_ok` |

`always_run` globs are added to every selection.

### The map

```json
{
  "metadata": { "commit": "abc1234", "recorded_at": "2026-12-28T20:00:00Z",
                "ruby": "4.1.0", "minitest": "6.1.0", "tests": 2389 },
  "boot":  { "config/application.rb": [1, 2, 3] },
  "tests": { "test/models/user_test.rb": ["app/models/user.rb", "config/roles.yml"] }
}
```

Paths are relative to the project root, sorted, so that two maps of the same
commit are identical byte for byte. For that reason the built map holds
`commit_time` (the time of the commit) in place of `recorded_at`, and the
map's age is measured from it.

### A stale map

The map says which commit it describes. Prediction diffs from that commit, not
only from the merge base, so edits made since the recording also count. That
selects more as the map ages and never fewer. `predict` prints the map's age and
warns past a configured number of days.

## 7. Phases, if the choice is C

Each phase ends with its tests passing and one commit series; nothing is
released.

| Phase | Work | Done when | Status |
|---|---|---|---|
| 1. Rename and skeleton | The chosen name everywhere; gemspec without TODOs; Minitest plugin entry; a fixture project under `test/fixtures` (a tiny library with five test files) that the gem's tests run in a subprocess | `rake test` passes; the fixture project runs with the gem loaded and recording off, with no change in its output | Done. Tests in `test/minitest/test_changed.rb` |
| 2. Record and merge | `Recorder`, `Strategies::Coverage`, `Boot`, `Store`, `merge` | On the fixture project the map names exactly the expected files for each test file; two recordings of one commit are identical; a run beside SimpleCov still reports coverage | Done. Tests in `test/minitest/changed/test_recording.rb`. The cost of recording in run time is not measured |
| 3. Diff and predict | `Diff`, `Predictor`, `Config`, `predict` with reasons | Every row of the rules table has a test on a scratch git repository; an unknown file selects everything | Done. Tests in `test_predictor.rb` and `test_diff_and_source.rb` |
| 4. Run, compare, replay | `run` (hands the files to the project's own test command), `compare` (failures of a full run against a prediction), `replay` (predict each of the last N merges) | A seeded fault in the fixture library is caught by the selective run; a fault hidden from the map shows up as an escape in `compare` | Done. Tests in `test_run_compare_replay.rb` |
| 5. Prove it on HTMseek | `FileReads` for recordings; rules for JavaScript tests and the two plugin sets; replay over 50 merges; one week of selective runs beside full runs | No unexplained escape in the week; the median selection and the fallback rate are written into the README as measured | Not started |

The whole suite is 80 runs and passes on Minitest 6.1 (`bundle exec rake test`)
and on Minitest 5 (`BUNDLE_GEMFILE=gemfiles/minitest5.gemfile bundle exec rake
test`), on Ruby 4.1.0. The work is committed and pushed on `develop` and `main`.

Phase 5 is the same measurement as Phase 0. No Phase 0 result is recorded
here, so for now there is no earlier result to compare with.

## 8. Risks

- **The saving may be small.** If most HTMseek changes touch files that ran at
  boot or shared helpers, most predictions fall back to everything. Phase 0
  was meant to measure this before any code was written; no result is recorded
  here, so this is still unknown. `replay` on HTMseek answers it.
- **Class bodies run once.** Associations, constants and DSL calls execute when
  a class is first loaded, so only the first test to load it records those
  lines. Recording with eager loading off helps; the rest is covered by the
  boot rule, which costs selectivity.
- **Recording costs time.** A coverage snapshot around every test reads the
  counts of every loaded file. The recording run will be slower than a normal
  run; how much was not measured in Phase 2 and is still to do.
- **Subprocesses and browsers are invisible.** Code run in a child process, or
  JavaScript run in a browser test, leaves no coverage. They need declared
  rules.
- **Duplicated effort.** A gem with the same purpose and the taken name exists
  (section 2).

## 9. Left out on purpose

- Selection below the test file (class or method level).
- Rails-specific recording of rendered views, queried tables and translation
  keys.
- Thread-based parallel recording.
- A CI integration. The gem prints files and commands; wiring is the project's.
- RSpec. `gitlab-crystalball` covers it.

## 10. What is left

1. Phase 5 on HTMseek: write its `.minitest-changed.yml` (rules for the
   recordings, the JavaScript tests and the two plugin sets), record a map, run
   `replay` over the last 50 merges into `develop`, then a week of `compare`
   beside full runs.
2. `Strategies::FileReads`, if the declared rules for recordings turn out to be
   too coarse in that trial.
3. Measure what recording costs in run time on HTMseek.
4. Write the measured median selection and fallback rate into the README.
5. Decide whether to publish to RubyGems. Until then the README installs from
   `github: "MadBomber/minitest-changed"`.
