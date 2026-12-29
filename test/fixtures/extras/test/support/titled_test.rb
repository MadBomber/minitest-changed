# frozen_string_literal: true

require_relative "../test_helper"

# A shared base class in a file whose name matches the test glob. It has no tests
# of its own: its class macro defines them in the subclasses, which live in other
# files. The block below is where Ruby says those test methods are written.
class TitledTest < Minitest::Test
  class << self
    # Defines a test: titled "ada lovelace", "Ada Lovelace"
    def titled(text, expected)
      define_method("test_title_of_#{text.tr(" ", "_")}") do
        assert_equal expected, Sample::Formatter.title(text)
      end
    end
  end
end
