# frozen_string_literal: true

require "cli_support"

# A user locked and unlocked from the command, and shown so.
class CLILockTest < Minitest::Test
    include CLISupport

    def test_locked_and_unlocked
        assert_equal 0, cli("lock", "ALICE")
        assert @users.locked?("alice")
        assert_match(/\Aalice locked/, out)
        assert_equal 0, cli("unlock", "alice")
        assert_match(/\Aalice unlocked, let in by/, out)
        refute @users.locked?("alice")
        assert_equal [%w[lock alice], %w[unlock alice]], changes
    end

    # Nothing changed, nothing told.
    def test_already_so
        assert_equal [0, "alice is not locked\n"], [cli("unlock", "alice"), out]
        cli("lock", "alice")
        @told.clear
        assert_equal [0, "alice is locked already\n"],
                     [cli("lock", "alice"), out]
        cli("lock", "alice", "--json")
        assert_equal({ "user" => "alice", "locked" => true }, json)
        assert_empty @told
    end

    def test_listed_since_when
        cli("list", "--json")
        assert_nil json.first.fetch("locked_at")
        @users.lock!("alice")
        cli("list", "--json")
        assert_match(/\A\d{4}-/, json.first["locked_at"])
        cli("list")
        assert_match(/^user +locked since +password/, out)
        assert_match(/^alice +\d{4}-\d\d-\d\d \d\d:\d\d +yes/, out)
    end

    def test_shown_since_when
        @users.lock!("alice")
        cli("show", "alice")
        assert_match(/^locked since +\d{4}-/, out)
    end

    def test_no_invitation_meanwhile
        cli("lock", "alice")
        assert_equal 1, cli("invite", "alice")
        assert_match(/alice is locked/, err)
    end
end
