# frozen_string_literal: true

require "totp_held"

# Wrong second proofs are counted by name alone too, since only who
# holds the first proof gives one: guesses from many addresses are
# counted together. A right one forgets them, and so does an invitation
# spent, from every address.
class SecondCountedTest < Minitest::Test
    include TotpHeld

    LIMIT = Sesam::Settings::LIMITS[:second_by_name]
    ELSEWHERE = "198.51.100.200"

    def setup
        super
        users.password!("alice", PASSWORD)
    end

    def test_guesses_from_many_addresses_are_counted_together
        LIMIT.times { refused(peer: "198.51.100.#{it + 1}") }
        assert_refusal 429, "too_many_tries",
                       second(code, peer: ELSEWHERE),
                       "a guess from another address was let through"
    end

    def test_a_right_one_forgets_the_wrong_ones
        (LIMIT - 1).times { refused }
        assert_equal 200, second(code)
        (LIMIT - 1).times { refused }
        assert_equal 200, second(code(1))
    end

    def test_an_invitation_spent_forgets_the_wrong_ones_everywhere
        LIMIT.times { refused }
        assert_refusal 429, "too_many_tries", second(code)
        token = users.invite("alice", recovery: true)
        assert_equal 200, call(:post, "/session/invite",
                               { token:, password: PASSWORD, totp: code },
                               peer: ELSEWHERE)
        assert_equal 200, second(code(1)),
                     "the second step is still locked where it was"
    end

    private

    def refused(peer: WAN)
        assert_refusal 403, "second_refused", second(wrong, peer:)
    end

    # alice's password, then `totp` as her second proof, from `peer`.
    def second(totp, peer: WAN)
        assert_equal 202, call(:post, "/session/password",
                               { name: "alice", password: PASSWORD }, peer:)
        call(:post, "/session/second",
             { pending: reply.dig("data", "pending"), totp: }, peer:)
    end
end
