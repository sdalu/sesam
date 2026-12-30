# frozen_string_literal: true

require "cli_support"

# What an application knows of a user and keeps out of a plain `list`:
# shown by --wide, by `show` and in JSON.
class CLIWideTest < Minitest::Test
    include CLISupport

    class Named < Sesam::CLI
        attr_accessor :told

        private

        def details(_name, _store) = { group: "staff", seen: "2026-12-30" }

        def wide_details(name, _store)
            told << name
            { email: "#{name}@example.org", seen: "2026-12-30 10:00" }
        end
    end

    def test_a_plain_list_neither_shows_nor_asks
        assert_equal 0, cli("list", klass: Named)
        assert_equal "user   password  group  seen\n" \
                     "alice  yes       staff  2026-12-30\n", out
        assert_empty @told
    end

    def test_a_wide_one_shows_all
        assert_equal 0, cli("list", "--wide", klass: Named)
        assert_match(/ addresses +group +seen +email$/, out)
        assert_match(/ staff +2026-12-30 10:00 +alice@example.org$/, out)
    end

    def test_show_says_all
        assert_equal 0, cli("show", "alice", klass: Named)
        assert_match(/^group +staff$/, out)
        assert_match(/^seen +2026-12-30 10:00$/, out)
        assert_match(/^email +alice@example.org$/, out)
    end

    def test_json_says_all_whatever_the_width
        all = { "group" => "staff", "seen" => "2026-12-30 10:00",
                "email" => "alice@example.org" }
        [%w[list], %w[list --wide]].each do |words|
            cli(*words, "--json", klass: Named)
            assert_equal all, json.first["details"]
        end
        cli("show", "alice", "--json", klass: Named)
        assert_equal all, json["details"]
    end

    # An application saying none, as every one before.
    def test_none_said
        @known["alice"] = "a@example.org"
        cli("list")
        plain = out
        cli("list", "--wide")
        assert_match(/ email$/, plain)
        assert_match(/ addresses +email$/, out)
    end
end
