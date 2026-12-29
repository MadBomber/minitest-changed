## [Unreleased]

### Fixed

- Recording no longer refuses a suite in which a test runs another test inside
  itself, in the same thread. What the inner test executes counts for the
  outer one. The message for a real thread-parallel run now names the test it
  was seen in. (#1)
- A test method inherited from a base class or a module is credited to the
  file of the class that runs it, not to the file the method is written in.
  Before, a change could select the base class's file alone, which runs none
  of the inherited tests. Record a new map to get the corrected crediting. (#2)
- A test that a base class's macro defines in a subclass is credited to the
  subclass's file. Its block is written in the base class's file, and that
  was where it was credited. The recorder now watches which files open each
  test class, so a class reopened in several test files still keeps each
  file's tests apart. Record a new map to get the corrected crediting. (#5)
- A changed test file also selects the test files that ran its code. Before,
  a change to a shared base class in a test file selected that file alone.
  A deleted test file that other tests used selects those tests.
- A removed line starting with `-- a/` was read as a file header in a diff.
- `replay` printed a git error for a commit without a parent.

### Added

- `replay --branch-commits` replays every commit reachable from the base
  branch that is not a merge. (#3)
- `replay` tallies the reasons for selecting everything and the first file
  each applied to, in the text and the JSON output. (#3)
- The map counts the tests of each test file (`runs`), and `replay` reports
  `median_test_share`, the selection weighted by tests. (#3)

## [0.0.1] - 2026-12-28

- Initial release
