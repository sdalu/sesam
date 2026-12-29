# frozen_string_literal: true

require "test_helper"

# An invitation issued while the server's clock was ahead, the clock
# then set right: created more than Spent::SKEW ahead of now, it is not
# open, as a session or a token so issued is none, or it would last its
# time and the clock's error besides.
class InvitationSkewTest < Minitest::Test
    NOW = Time.utc(2026, 12, 29, 12)
    SKEW = Sesam::Spent::SKEW
    AHEAD = NOW + (365 * 86_400)

    def setup
        @store = TestStore.fresh
        @users = Sesam::Users.new(@store)
        @users.add("alice")
    end

    def test_one_issued_ahead_is_not_open
        token = @users.invite("alice", now: AHEAD)
        assert_nil @users.invitation(token, now: NOW)
        assert_nil @users.list(now: NOW).first.invite
        assert_equal 0, @users.uninvite("alice", now: NOW)
    end

    def test_one_issued_ahead_is_not_accepted
        token = @users.invite("alice", now: AHEAD)
        ran = false
        assert_nil(@users.accept_invitation(token, now: NOW) { ran = true })
        refute ran, "the block of an invitation not open ran"
    end

    # A recovery link is not issued over an open one, mailed already:
    # one not open holds none back, and goes.
    def test_a_recovery_link_issued_ahead_holds_none_back
        ahead = @users.invite("alice", recovery: true, now: AHEAD)
        refute @users.recovering?("alice", now: NOW)
        link = @users.invite("alice", recovery: true, now: NOW)
        refute_nil link, "a link not open held the next one back"
        refute_nil @users.invitation(link, now: NOW)
        assert_nil @users.invitation(ahead, now: AHEAD), "not withdrawn"
    end

    def test_the_skew_itself_is_allowed
        token = @users.invite("alice", now: NOW + SKEW)
        refute_nil @users.invitation(token, now: NOW)
        late = @users.invite("alice", now: NOW + SKEW + 1)
        assert_nil @users.invitation(late, now: NOW)
    end
end
