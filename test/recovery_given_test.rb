# frozen_string_literal: true

require "web_support"

# A link asked for from the sign-in screen issues nothing while the
# user holds an open invitation an administrator gave them: the link
# would withdraw it, and an administrator's invitation is the answer to
# what the mailbox cannot fix. The answer is the same as always, so
# that it tells nothing.
class RecoveryGivenTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { recovery: true }
        @profiles["alice"] = { email: "alice@example.org" }
    end

    def test_an_administrator_s_invitation_is_left_alone
        given = users.invite("alice")
        assert_equal 202, call(:post, "/session/recover", { who: "alice" })
        assert_equal({ "data" => { "asked" => true } }, reply)
        refute_nil users.invitation(given), "the invitation was replaced"
        assert_equal 1, @store.count(:invites)
        assert_empty @told.select { it.first == :invited }, "a link was mailed"
    end

    # A recovery link of theirs is replaced, as the newest always is.
    def test_a_recovery_link_is_replaced
        users.invite("alice", recovery: true)
        call(:post, "/session/recover", { who: "alice" })
        assert_equal(1, @told.count { it.first == :invited })
    end

    def test_users_say_whether_an_invitation_is_open
        refute users.invited?("alice"), "none was issued"
        users.invite("alice", recovery: true)
        refute users.invited?("alice"), "a recovery link is no given one"
        assert users.invited?("alice", recovery: true)
        users.invite("alice")
        assert users.invited?("alice")
    end
end
