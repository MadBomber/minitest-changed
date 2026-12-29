# frozen_string_literal: true

# Runs the suite in a forked copy of this process, as process-based parallel workers do.
Dir.glob("test/**/*_test.rb").each { |file| require File.expand_path(file) }

worker = fork do
  passed = Minitest.run(["--seed", "1"])
  Minitest::Changed.recorder&.write
  exit!(passed ? 0 : 1)
end
Process.wait(worker)
# Leaves without Minitest's autorun, which would run the suite once more in this process.
exit!($?.exitstatus) # rubocop:disable Style/SpecialGlobalVars
