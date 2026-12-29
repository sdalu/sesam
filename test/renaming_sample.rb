# frozen_string_literal: true

# docs/users.md's section Renaming a user: its sample, and what it says
# to leave out of it on an older database.
module RenamingSample
    SECTION = File.read(File.expand_path("../docs/users.md", __dir__))
                  .to_s[/^#### Renaming a user\n.*?(?=^####? )/m].to_s

    # The section's first Ruby sample, its last call left out.
    METHOD = SECTION[/^```ruby\n(.*?)^```/m, 1].to_s[/^def rename.*?^end\n/m]

    # Each part of it a database below a version has no use for: the
    # version, and the part as the sample writes it.
    LEFT_OUT = SECTION.scan(/^- below version (\d+), `([^`]+)`/)
                      .map { |version, part| [version.to_i, part] }.freeze

    # The sample as a database at `version` takes it.
    def self.at(version)
        parts = LEFT_OUT.filter_map { |below, part| part if version < below }
        parts.reduce(METHOD) do |code, part|
            code.sub(/,? #{Regexp.escape(part)}/, "")
        end
    end
end
