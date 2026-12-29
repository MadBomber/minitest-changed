# frozen_string_literal: true

require "test_helper"

class TestDiffAndSource < Minitest::Test
  Diff = Minitest::Changed::Diff
  RubySource = Minitest::Changed::RubySource

  def test_hunks_give_the_old_lines_a_change_touches
    output = <<~DIFF
      diff --git a/lib/a.rb b/lib/a.rb
      --- a/lib/a.rb
      +++ b/lib/a.rb
      @@ -3,2 +3,2 @@ class A
      @@ -10 +10 @@ def x
      @@ -20,0 +21,4 @@ end
      diff --git a/new.rb b/new.rb
      --- /dev/null
      +++ b/new.rb
      @@ -0,0 +1,2 @@
    DIFF

    assert_equal({ "lib/a.rb" => [3, 4, 10, 20, 21] }, Diff.parse_hunks(output))
  end

  def test_a_removed_line_that_looks_like_a_file_header_is_not_one
    output = <<~DIFF
      diff --git a/db/q.sql b/db/q.sql
      --- a/db/q.sql
      +++ b/db/q.sql
      @@ -3 +3 @@
      --- a/old note
      +-- new note
      @@ -9 +9 @@
      -x
      +y
    DIFF

    assert_equal({ "db/q.sql" => [3, 9] }, Diff.parse_hunks(output))
  end

  def test_a_binary_file_has_no_hunks_and_does_not_take_the_next_files
    output = <<~DIFF
      diff --git a/logo.png b/logo.png
      Binary files a/logo.png and b/logo.png differ
      diff --git a/lib/a.rb b/lib/a.rb
      --- a/lib/a.rb
      +++ b/lib/a.rb
      @@ -2 +2 @@
    DIFF

    assert_equal({ "lib/a.rb" => [2] }, Diff.parse_hunks(output))
  end

  def test_name_status_reads_renames_and_plain_changes
    output = "M\0lib/a.rb\0R087\0lib/old.rb\0lib/new.rb\0A\0lib/b.rb\0D\0lib/c.rb\0"

    assert_equal [
      [:modified, "lib/a.rb", "lib/a.rb"],
      [:renamed, "lib/old.rb", "lib/new.rb"],
      [:added, nil, "lib/b.rb"],
      [:deleted, "lib/c.rb", "lib/c.rb"]
    ], Diff.parse_name_status(output)
  end

  def test_comments_blank_lines_and_spacing_are_not_changes
    old = "def add(a, b)\n  a + b\nend\n"
    new = "# Adds.\n\ndef add(a,b)\n  a+b # sum\nend\n=begin\ndoc\n=end\n"

    assert RubySource.equivalent?(old, new)
  end

  def test_spacing_that_changes_the_meaning_is_a_change
    refute RubySource.equivalent?("foo - 1\n", "foo -1\n")
  end

  def test_magic_comments_data_sections_and_line_numbers_are_changes
    refute RubySource.equivalent?("x = 'a'\n", "# frozen_string_literal: true\nx = 'a'\n")
    refute RubySource.equivalent?("x = 1\n__END__\na\n", "x = 1\n__END__\nb\n")
    refute RubySource.equivalent?("p __LINE__\n", "\np __LINE__\n")
  end

  def test_unparsable_source_is_a_change
    refute RubySource.equivalent?("def x\n", "def x\n# c\n")
  end
end
