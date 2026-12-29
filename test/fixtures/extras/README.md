Files the gem's tests copy into a scratch copy of `../sample` for single cases.
They are kept apart so that the sample project itself stays at five test files.

- `test/nested_test.rb`: a test that runs another test inside itself.
- `lib/sample/shape.rb`, `test/support/shape_test.rb`, `test/shapes/*_test.rb`:
  a base class with a test method, two subclasses in files of their own, and a
  source file only the inherited method uses.
