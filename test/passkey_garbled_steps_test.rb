# frozen_string_literal: true

require "web_support"

# An authenticator's answer altered in any field is a refusal, never an
# error, at the steps test/passkey_garbled_test.rb leaves out: 422
# passkey_not_registered for an invitation's passkey, 403
# second_refused at a sign-in's second step, 403 passkey_refused at a
# passkey confirmation, whatever the webauthn gem raised reading it.
class PasskeyGarbledStepsTest < Minitest::Test
    include WebSupport

    # Each alteration of an assertion (a sign-in's answer).
    ASSERTION = {
        type: ->(got) { got["type"] = "x" },
        raw_id: ->(got) { got["rawId"] = "" },
        authenticator_data: lambda do |got|
            got["response"]["authenticatorData"] = "AAAA"
        end,
        signature: ->(got) { got["response"]["signature"] = "AAAA" }
    }.freeze

    # Each alteration of an attestation (a registration's answer).
    ATTESTATION = {
        type: ->(made) { made["type"] = "x" },
        raw_id: ->(made) { made["rawId"] = "" },
        attestation_object: lambda do |made|
            made["response"]["attestationObject"] = "AAAA"
        end
    }.freeze

    def setup
        super
        @given = { proofs: %w[passkey] }
        @client = WebAuthn::FakeClient.new(ORIGIN)
    end

    ATTESTATION.each do |field, alter|
        define_method("test_an_invitation_s_passkey_with_#{field}_altered") do
            token = users.invite("alice")
            call(:post, "/session/invite/challenge", { token: })
            made = @client.create(challenge: reply.dig("data", "challenge"),
                                  user_verified: true)
            alter.call(made)
            refused(422, "passkey_not_registered") do
                call(:post, "/session/invite/passkey",
                     { token:, credential: made })
            end
            refute_nil users.invitation(token), "the invitation was spent"
        end
    end

    ASSERTION.each do |field, alter|
        define_method("test_a_second_step_with_#{field}_altered") do
            pending = first_proof
            call(:post, "/session/second/challenge", { pending: })
            got = @client.get(challenge: reply.dig("data", "challenge"))
            alter.call(got)
            refused(403, "second_refused") do
                call(:post, "/session/second", { pending:, credential: got })
            end
        end

        define_method("test_a_confirmation_with_#{field}_altered") do
            registered
            call(:post, "/session/confirm/challenge")
            got = @client.get(challenge: reply.dig("data", "challenge"),
                              user_verified: true)
            alter.call(got)
            refused(403, "passkey_refused") do
                call(:post, "/confirm", { credential: got })
            end
        end
    end

    private

    # The block's call answered `status` and `code`, not an error.
    def refused(status, code)
        yield
        assert_equal [status, code], [last_response.status, reply["code"]],
                     "an altered answer not refused"
    end

    # alice signed in, a passkey of hers registered.
    def registered
        signed_in_as_alice
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = @client.create(challenge: reply.dig("data", "challenge"),
                              user_verified: true)
        call(:post, "/passkeys", { credential: made, label: "key" })
    end

    # alice's password given, her passkey registered first: the pending
    # token of her second step.
    def first_proof
        registered
        clear_cookies
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        reply.dig("data", "pending")
    end
end
