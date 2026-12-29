# frozen_string_literal: true

require "passkey_answers"
require "totp_held"

# The second step completes at once: the pending token's spend and the
# second proof's in one transaction. Of two completions of one pending
# sign-in, the one finding its pending token spent by the other spends
# nothing, its code still good where the pending token is.
class SecondAtomicTest < Minitest::Test
    include TotpHeld

    # A throttle that, once armed, spends the pending token as a second
    # proof is checked: another completion winning meanwhile, itself a
    # request that counts its try.
    class Racing < Sesam::Throttle
        attr_accessor :race

        def attempt!(...)
            meanwhile = race
            self.race = nil
            meanwhile&.call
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

    # The same with a passkey, its ceremony spent by the winner: the
    # answer sent twice (a double click). Its cookie is dropped, and no
    # failure counted: the one try the limit leaves is still there.
    def test_a_completion_whose_ceremony_the_winner_spent_is_closed
        by_passkey(limits: { second_by_try: 1 })
        given = answered
        won = nil
        @throttle.race = -> { won = again(given) }
        assert_equal 404, call(:post, "/session/second", given)
        assert_equal [200, "pending_closed"], [won, reply["code"]]
        assert_match(/ceremony_second=;/, last_response["Set-Cookie"])
        assert_equal 200, call(:post, "/session/second", answered),
                     "a failure was counted for the completion that lost"
    end

    # A ceremony spent with the sign-in still open is the ceremony's
    # refusal: the sign-in goes on with another.
    def test_a_closed_ceremony_leaves_an_open_sign_in_open
        by_passkey
        given = answered
        clear_cookies
        assert_refusal 422, "ceremony_closed",
                       call(:post, "/session/second", given)
        assert_equal 200, call(:post, "/session/second",
                               answered(given[:pending]))
    end

    private

    # alice completing with a passkey of hers.
    def by_passkey(**given)
        @given.merge!(given, second: %w[totp passkey])
        @client = WebAuthn::FakeClient.new(ORIGIN, encoding: :base64url)
        made = @client.create(user_verified: true)
        key = WebAuthn::Credential.from_create(made)
        Sesam::Passkeys.new(@store).add(
            "alice", id: key.id, public_key: key.public_key,
                     sign_count: key.sign_count, label: nil
        )
    end

    # What completes `pending` with her passkey: the body.
    def answered(pending = pending_sign_in)
        call(:post, "/session/second/challenge", { pending: })
        { pending:, credential: @client.get(
            challenge: reply.dig("data", "challenge"), user_verified: true,
            user_handle: PasskeyAnswers.handle("alice")
        ) }
    end

    # `given` sent as a request of its own, meanwhile: its status.
    def again(given)
        cookies = rack_mock_session.cookie_jar.for(URI("#{ORIGIN}/"))
        env = from(WAN, "CONTENT_TYPE" => "application/json",
                        "HTTP_COOKIE" => cookies)
        env[:input] = JSON.generate(given)
        Rack::MockRequest.new(app).post("#{ORIGIN}/session/second", env).status
    end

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
