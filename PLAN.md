# Plan: test selection for Minitest, after crystalball

Written 2026-12-28. Nothing here is built yet. The directory holds only what
`bundle gem` generated, with no commit.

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

So the first step of this plan is a decision, not code (Phase 0).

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
  project requires the gem in its `test_helper.rb`, and the gem registers
  itself with `Minitest.register_plugin`.
- **Ruby 3.2 or newer**, as the generated gemspec says.
- **Every method testable alone.** Recording, diffing and predicting are plain
  objects that take data and return data; only thin edges touch Minitest, git
  and the file system.

### Parts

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
commit are identical byte for byte.

### A stale map

The map says which commit it describes. Prediction diffs from that commit, not
only from the merge base, so edits made since the recording also count. That
selects more as the map ages and never fewer. `predict` prints the map's age and
warns past a configured number of days.

## 7. Phases, if the choice is C

Each phase ends with its tests passing and one commit series; nothing is
released.

| Phase | Work | Done when |
|---|---|---|
| 1. Rename and skeleton | The chosen name everywhere; gemspec without TODOs; Minitest plugin entry; a fixture project under `test/fixtures` (a tiny library with five test files) that the gem's tests run in a subprocess | `rake test` passes; the fixture project runs with the gem loaded and recording off, with no change in its output |
| 2. Record and merge | `Recorder`, `Strategies::Coverage`, `Boot`, `Store`, `merge` | On the fixture project the map names exactly the expected files for each test file; two recordings of one commit are identical; a run beside SimpleCov still reports coverage |
| 3. Diff and predict | `Diff`, `Predictor`, `Config`, `predict` with reasons | Every row of the rules table has a test on a scratch git repository; an unknown file selects everything |
| 4. Run, compare, replay | `run` (hands the files to the project's own test command), `compare` (failures of a full run against a prediction), `replay` (predict each of the last N merges) | A seeded fault in the fixture library is caught by the selective run; a fault hidden from the map shows up as an escape in `compare` |
| 5. Prove it on HTMseek | `FileReads` for recordings; rules for JavaScript tests and the two plugin sets; replay over 50 merges; one week of selective runs beside full runs | No unexplained escape in the week; the median selection and the fallback rate are written into the README as measured |

Phase 5 is the same measurement as Phase 0, so the two results can be compared.

## 8. Risks

- **The saving may be small.** If most HTMseek changes touch files that ran at
  boot or shared helpers, most predictions fall back to everything. Phase 0
  measures this before any code is written.
- **Class bodies run once.** Associations, constants and DSL calls execute when
  a class is first loaded, so only the first test to load it records those
  lines. Recording with eager loading off helps; the rest is covered by the
  boot rule, which costs selectivity.
- **Recording costs time.** A coverage snapshot around every test reads the
  counts of every loaded file. The recording run will be slower than a normal
  run; how much is measured in Phase 2.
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
