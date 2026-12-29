# frozen_string_literal: true

require "totp_held"

# The second step completes at once: the pending token's spend and the
# second proof's in one transaction. Of two completions of one pending
# sign-in, the one finding its pending token spent by the other spends
# nothing, its code still good where the pending token is.
class SecondAtomicTest < Minitest::Test
    include TotpHeld

    # A throttle that, once armed, spends the pending token as a second
    # proof is checked: another completion winning meanwhile.
    class Racing < Sesam::Throttle
        attr_accessor :race

        def attempt!(...)
            race&.call
            self.race = nil
            super
        end
    end

    def setup
        super
        @throttle = Racing.new(window: 900)
        @given[:throttle] = @throttle
        users.password!("alice", PASSWORD)
    end

    def test_a_completion_losing_the_race_spends_no_code
        pending = pending_sign_in
        taken = code
        @throttle.race = -> { spend(pending) }
        assert_equal 404, call(:post, "/session/second",
                               { pending:, totp: taken })
        assert_equal "pending_closed", reply["code"]
        assert_equal 200, call(:post, "/session/second",
                               { pending: pending_sign_in, totp: taken }),
                     "the code was spent by a completion that lost"
    end

    # Its code spent by the completion that won, the loser's is no wrong
    # one: its sign-in is closed, no failure counted.
    def test_a_completion_whose_code_the_winner_spent_is_closed
        pending = pending_sign_in
        taken = code
        @throttle.race = -> { won(pending, taken) }
        assert_equal 404, call(:post, "/session/second",
                               { pending:, totp: taken })
        assert_equal "pending_closed", reply["code"]
    end

    private

    # `pending` completed with `taken`: both spent.
    def won(pending, taken)
        totps = Sesam::Totps.new(@store)
        assert totps.spend!(totps.of("alice"), TOTP.step_of(@secret, taken))
        spend(pending)
    end

    def pending_sign_in
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        reply.dig("data", "pending")
    end

    def spend(pending)
        app.test_settings.session.tokens.spend!("second", pending,
                                                store: @store)
    end
end
