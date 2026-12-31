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

    # docs/command.md's way of taking an account back: each command
    # serves on one locked, and nothing someone else added is left.
    def test_an_account_in_other_hands_is_emptied_while_locked
        passkeys = Sesam::Passkeys.new(@store)
        passkeys.add("alice", id: "c1", public_key: "pk", sign_count: 0,
                              label: nil)
        @users.key("alice")
        assert_equal [0] * 5, taken_back(@users.keys_of("alice").first.id)
        assert_empty passkeys.of("alice") + @users.keys_of("alice")
    end

    # The statuses of the guide's commands, alice's one key `id`.
    def taken_back(id)
        [cli("lock", "alice"),
         cli("password", "alice", "--stdin", input: "a new long one\n"),
         cli("signout", "alice", "--passkeys"),
         cli("key", "remove", "alice", id.to_s), cli("unlock", "alice")]
    end

    def test_no_invitation_meanwhile
        cli("lock", "alice")
        assert_equal 1, cli("invite", "alice")
        assert_match(/alice is locked/, err)
    end
end
