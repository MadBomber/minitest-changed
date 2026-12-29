# frozen_string_literal: true

# Minitest 5 finds and loads minitest/*_plugin.rb by itself. Recording still needs
# "minitest/changed" required at the top of test_helper.rb, so coverage starts early.
require_relative "changed"
