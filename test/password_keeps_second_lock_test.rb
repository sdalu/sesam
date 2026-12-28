# frozen_string_literal: true

require "totp_held"

# A right password forgets no second proof's failures: whoever guessed
# the password still meets the second step's lockout, whatever they
# confirm with the password meanwhile (DESIGN: the password must not
# reset a second's count).
class PasswordKeepsSecondLockTest < Minitest::Test
    include TotpHeld

    KEY = { "HTTP_AUTHORIZATION" => "Bearer #{ALICE}" }.freeze

    def test_a_password_confirmation_lifts_no_second_lockout
        users.password!("alice", PASSWORD)
        pending = first_proof
        Sesam::Settings::LIMITS[:second_by_name].times do
            assert_refusal 403, "second_refused", second(pending, wrong)
        end
        assert_equal 200, call(:post, "/confirm", { current: PASSWORD }, **KEY)
        assert_refusal 429, "too_many_tries",
                       second(first_proof, code),
                       "a password confirmation lifted the second's lockout"
    end

    private

    def first_proof
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        reply.dig("data", "pending")
    end

    def second(pending, totp)
        call(:post, "/session/second", { pending:, totp: })
    end
end
