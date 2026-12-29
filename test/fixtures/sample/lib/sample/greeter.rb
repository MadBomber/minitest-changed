# frozen_string_literal: true

module Sample
  class Greeter
    GREETING = File.expand_path("../../data/greeting.txt", __dir__)

    def greet(name)
      "#{File.read(GREETING).strip}, #{Formatter.title(name)}!"
    end
  end
end
