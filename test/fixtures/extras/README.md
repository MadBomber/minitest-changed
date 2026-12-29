Files the gem's tests copy into a scratch copy of `../sample` for single cases.
They are kept apart so that the sample project itself stays at five test files.

- `test/nested_test.rb`: a test that runs another test inside itself.
- `lib/sample/shape.rb`, `test/support/shape_test.rb`, `test/shapes/*_test.rb`:
  a base class with a test method, two subclasses in files of their own, and a
  source file only the inherited method uses.
- `test/support/titled_test.rb`, `test/titles/*_test.rb`: a base class whose
  class macro defines tests, called from two subclasses in two files.
- `test/reopened/*_test.rb`: one class written in two test files.
- `lib/sample/motto.rb`, `test/motto_*_test.rb`: constants written over several
  lines, a test that runs the file's method and a test that only reads the
  constants.
- `lib/sample/late.rb`, `test/late_*_test.rb`: a file that is autoloaded by
  whichever test names its constant first.
- `fork_run.rb`: runs the suite in a forked copy of the process.
