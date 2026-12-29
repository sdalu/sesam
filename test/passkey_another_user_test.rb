# frozen_string_literal: true

require "web_support"
require "passkey_answers"

# A passkey proves its own user alone: bruno's, answering the challenge
# alice was given, neither completes her sign-in's second step nor
# confirms a change of hers, however right its signature.
class PasskeyAnotherUserTest < Minitest::Test
    include WebSupport

    def setup
        super
        @clients = %w[alice bruno].to_h { [it, registered(it)] }
        users.password!("alice", PASSWORD)
    end

    def test_another_user_s_passkey_completes_no_second_step
        @given = { second: %w[passkey] }
        assert_refusal 403, "second_refused", second_by("bruno"),
                       "bruno's passkey completed alice's sign-in"
        assert_equal 200, second_by("alice")
    end

    def test_another_user_s_passkey_confirms_nothing
        signed_in_as_alice
        assert_refusal 403, "passkey_refused", confirmed_by("bruno"),
                       "bruno's passkey confirmed alice's change"
        assert_equal 200, confirmed_by("alice")
    end

    private

    # The authenticator holding a passkey registered for `name`.
    def registered(name)
        keys = Sesam::Passkeys.new(@store)
        passkey = Sesam::Passkey.new(ORIGIN)
        options = passkey.registration_for(name, keys)
        client = WebAuthn::FakeClient.new(ORIGIN)
        made = client.create(challenge: options.challenge,
                             user_verified: true)
        passkey.register!(name, made, options.challenge, keys)
        client
    end

    # alice's password, then `name`'s passkey over the challenge her
    # second step asks.
    def second_by(name)
        assert_equal 202, signed_in_as_alice
        pending = reply.dig("data", "pending")
        call(:post, "/session/second/challenge", { pending: })
        call(:post, "/session/second",
             { pending:, credential: asserted(name) })
    end

    def confirmed_by(name)
        call(:post, "/session/confirm/challenge")
        call(:post, "/confirm", { credential: asserted(name) })
    end

    # `name`'s passkey over the challenge just answered.
    def asserted(name)
        @clients.fetch(name).get(
            challenge: reply.dig("data", "challenge"), user_verified: true,
            user_handle: PasskeyAnswers.handle(name)
        )
    end
end
