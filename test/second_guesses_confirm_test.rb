# frozen_string_literal: true

require "totp_held"

# Wrong second steps by name (second_by_name) and a confirmation's by an
# app or a passkey guess at the same proofs, so they are one count: once
# a sign-in's are spent, by whoever holds the first proof, the owner
# confirms by neither until the window passes, from any address, and by
# their password still. Wrong confirmations hold up no second step.
class SecondGuessesConfirmTest < Minitest::Test
    include TotpHeld

    def setup
        super
        routed
        signed_in_as_alice
        call(:post, "/session/second", { pending:, totp: code })
        passkey_added
        @owner = last_request.env["HTTP_COOKIE"]
    end

    def test_wrong_second_steps_hold_up_an_app_and_a_passkey
        guessed_out
        assert_refusal 429, "too_many_tries", by("totp", totp: code(1))
        assert_refusal 429, "too_many_tries", by("passkey", credential: {})
        assert_equal 200, by("password", current: PASSWORD),
                     "the password was held up with them"
    end

    def test_they_are_held_up_for_the_window_alone
        guessed_out
        later = Sesam::Throttle.now + 901
        Sesam::Throttle.stub(:now, later) do
            assert_equal 200, by("totp", totp: code(1))
        end
    end

    # Who holds no first proof reaches no second step to guess at.
    def test_no_one_without_the_first_proof_holds_them_up
        6.times { guess(it, password: "not the password") }
        assert_equal 200, by("totp", totp: code(1))
    end

    private

    # POST /by/KIND: its caller confirmed by that kind.
    def routed
        app.post("/by/:kind") do
            name = sesam.confirm!(sesam.body, by: [params["kind"]])
            sesam.answer({ name: })
        end
    end

    def passkey_added
        client = WebAuthn::FakeClient.new(ORIGIN)
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        assert_equal 201, call(:post, "/passkeys",
                               { credential: created(client) })
    end

    def pending = reply.dig("data", "pending")

    # Five wrong codes at a sign-in's second step, each from an address
    # of its own, by one who holds the password.
    def guessed_out = 5.times { guess(it, password: PASSWORD) }

    def guess(round, password:)
        clear_cookies
        peer = "198.51.100.#{round}"
        call(:post, "/session/password", { name: "alice", password: }, peer:)
        call(:post, "/session/second", { pending:, totp: wrong }, peer:)
    end

    # alice's confirmation by `kind`, from an address of her own.
    def by(kind, **proof)
        clear_cookies
        call(:post, "/by/#{kind}", proof,
             peer: "203.0.113.99", "HTTP_COOKIE" => @owner)
    end
end
