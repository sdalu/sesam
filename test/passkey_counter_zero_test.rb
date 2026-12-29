# frozen_string_literal: true

require "web_support"
require "passkey_answers"

# A synced passkey's counter stays 0 and so tells no answer sent twice:
# its ceremony does, spent in the store with the confirmation, whatever
# cookie the browser sends back. Signing in by one asks its user handle,
# which a passkey stored by its authenticator always returns.
class PasskeyCounterZeroTest < Minitest::Test
    include WebSupport

    def setup
        super
        signed_in_as_alice
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        @client = WebAuthn::FakeClient.new(ORIGIN)
        call(:post, "/passkeys", { credential: created(@client) })
    end

    def test_an_assertion_confirms_once
        call(:post, "/session/confirm/challenge")
        again = { "HTTP_COOKIE" => cookies_held }
        credential = asserted
        assert_equal 200, call(:post, "/confirm", { credential: }, **again)
        assert_equal [0], Sesam::Passkeys.new(@store).of("alice")
                                         .map(&:sign_count)
        assert_refusal 422, "ceremony_closed",
                       call(:post, "/confirm", { credential: }, **again),
                       "one assertion confirmed twice"
    end

    def test_a_sign_in_with_no_user_handle_is_refused
        assert_refusal 403, "passkey_refused", signed_in_by(nil),
                       "a passkey naming no user signed in"
        assert_equal 200, signed_in_by(PasskeyAnswers.handle("alice"))
    end

    private

    # The cookies the browser holds, as it sends them.
    def cookies_held
        rack_mock_session.cookie_jar.for(URI("https://#{HOST}/confirm"))
    end

    def asserted(**)
        @client.get(challenge: reply.dig("data", "challenge"),
                    user_verified: true, sign_count: 0, **)
    end

    def signed_in_by(user_handle)
        clear_cookies
        call(:post, "/session/challenge")
        call(:post, "/session", { credential: asserted(user_handle:) })
    end
end
