# frozen_string_literal: true

require "cli_support"

# docs/command.md's Ruby samples, made classes a test runs.
module CLISamples
    include CLISupport

    GUIDE = File.read(File.expand_path("../docs/command.md", __dir__))
    SAMPLES = GUIDE.scan(/^```ruby\n(.*?)^```/m).flatten.freeze

    private

    # `name`, defined by the samples numbered, the line running the
    # command left out.
    def made(*samples, name)
        code = samples.map { SAMPLES.fetch(it) }.join("\n")
        space = Module.new
        space.module_eval(code.sub(/^exit .*$/, ""))
        space.const_get(name)
    end
end
