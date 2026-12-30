# frozen_string_literal: true

require "cli_support"

# What an application adds below `show` (sections).
class CLISectionsTest < Minitest::Test
    include CLISupport

    AT = Time.utc(2031, 5, 6, 7, 8, 9)

    class Telling < AppUsers
        attr_accessor :asked

        private

        def sections(name, _store)
            (self.asked ||= []) << name
            { "Last changes" => [{ at: AT, what: "add\e[2J" },
                                 { what: "lock", by: "root" }],
              "Notes" => %W[a\nline b], "Groups" => [] }
        end
    end

    SHOWN = <<~TEXT
        Last changes
        at                       what     by
        2031-05-06 07:08:09 UTC  add [2J  -
        -                        lock     root

        Notes
        a line
        b

        Groups
        none
    TEXT

    def test_rows_and_lines_below_all_else
        assert_equal 0, cli("show", "ALICE", klass: Telling)
        assert_equal SHOWN, out[/^Last changes.*/m]
        assert_match(/^Passkeys\nnone\n\nLast changes$/, out)
    end

    def test_under_their_own_key_as_json
        assert_equal 0, cli("show", "alice", "--json", klass: Telling)
        said = json["sections"]
        assert_equal "2031-05-06T07:08:09.000Z",
                     said["Last changes"].first["at"]
        assert_equal ["Last changes", "Notes", "Groups"], said.keys
        assert_equal [], said["Groups"]
    end

    def test_none_unless_said
        cli("show", "alice", "--json")
        assert_empty json["sections"]
        cli("show", "alice")
        assert_equal "none\n", out.lines.last
    end

    # Refused alike as text and as JSON.
    def test_what_is_no_list_is_refused
        [nil, "text", { a: 1 }].each do |held|
            klass = Class.new(AppUsers) do
                define_method(:sections) { |*| { "Notes" => held } }
            end
            [%w[show alice], %w[show alice --json]].each do |words|
                assert_equal 1, cli(*words, klass:)
                assert_match(/sections: Notes: .*, not an Array$/, err)
            end
        end
    end

    def test_titles_and_names_reach_no_terminal_as_they_are
        klass = Class.new(AppUsers) do
            define_method(:sections) { |*| { "A\e[2J" => [{ "b\e[2J" => 1 }] } }
            define_method(:details) { |*| { "c\e[2J" => 1 } }
        end
        assert_equal 0, cli("show", "alice", klass:)
        refute_includes out, "\e"
        cli("list", klass:)
        refute_includes out, "\e"
    end

    # Asked for `show` alone: `list` pays nothing for them.
    def test_a_list_asks_for_none
        klass = Class.new(AppUsers) { define_method(:sections) { |*| raise } }
        assert_equal 0, cli("list", klass:)
    end
end
