## [Unreleased]

## [0.0.4] - 2026-12-29

### Fixed

Each of these let a failing test stay out of a selection. Record a new map
to get the corrected boot lines.

- A map recorded in forked workers has the boot lines of a map recorded in
  one process. Ruby empties the line counts of a forked child, so `boot`
  held only what a worker ran before its first test, and a changed constant
  selected a few test files in place of everything. The recorder now notes
  the lines run so far before each fork (`Process._fork`), and every worker
  starts from them. (#6)
- The load-time lines of a file that a test loaded (`autoload`, Zeitwerk
  without eager loading, a `require` inside a method) are boot lines. Before,
  they counted as lines of the test that happened to load the file, so a
  changed constant selected that test alone, and the map changed with the
  order of the run. That test is credited with the file only if it ran a
  line inside a method or a block. (#7)
- Every line of a statement that ran at load is a boot line. Coverage counts
  a statement on one line, so a change on another line of a heredoc, an array
  or a hash constant selected only the tests that executed the file. (#8)

### Changed

- The gem depends on `prism`, to find the lines of a statement. It is a
  default gem from Ruby 3.3.
- The README says when two recordings of one commit give the same map.

## [0.0.3] - 2026-12-28

### Fixed

- A test that a base class's macro defines in a subclass is credited to the
  subclass's file. Its block is written in the base class's file, and that
  was where it was credited. The recorder now watches which files open each
  test class, so a class reopened in several test files still keeps each
  file's tests apart. Record a new map to get the corrected crediting. (#5)
- A changed test file also selects the test files that ran its code. Before,
  a change to a shared base class in a test file selected that file alone.
  A deleted test file that other tests used selects those tests.

## [0.0.2] - 2026-12-28

### Fixed

- Recording no longer refuses a suite in which a test runs another test inside
  itself, in the same thread. What the inner test executes counts for the
  outer one. The message for a real thread-parallel run now names the test it
  was seen in. (#1)
- A test method inherited from a base class or a module is credited to the
  file of the class that runs it, not to the file the method is written in.
  Before, a change could select the base class's file alone, which runs none
  of the inherited tests. Record a new map to get the corrected crediting. (#2)

### Added

- `replay --branch-commits` replays every commit reachable from the base
  branch that is not a merge. (#3)
- `replay` tallies the reasons for selecting everything and the first file
  each applied to, in the text and the JSON output. (#3)
- The map counts the tests of each test file (`runs`), and `replay` reports
  `median_test_share`, the selection weighted by tests. (#3)

## [0.0.1] - 2026-12-28

- Initial release
