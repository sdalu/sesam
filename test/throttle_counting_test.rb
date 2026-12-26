# frozen_string_literal: true

require "web_support"

# Whom a failed sign-in is counted against, and what lifts it.
class ThrottleCountingTest < Minitest::Test
    include WebSupport

    HOME   = "2001:db8:0:1::10"
    SAME   = "2001:db8:0:1:ffff::77"
    OTHER  = "2001:db8:0:2::10"

    # One subscriber holds a whole /64: a new address in it is the same
    # guesser, another /64 is someone else.
    def test_an_ipv6_guesser_is_counted_by_its_subscriber_prefix
        users.password!("alice", PASSWORD)
        5.times { sign_in("wrong password!!", peer: HOME) }
        assert_equal 429, sign_in(PASSWORD, peer: SAME)
        assert_equal 200, sign_in(PASSWORD, peer: OTHER)
    end

    private

    def sign_in(password, name: "alice", peer: WAN)
        call(:post, "/session/password", { name:, password: }, peer:)
    end
end
