# frozen_string_literal: true

require "web_support"

# A security key (registered `discoverable: false`) proves possession
# alone: it signs no one in and confirms nothing, and serves only as a
# second proof. Where `second` names no passkey it would serve for
# nothing, so its registration is refused (404 security_key_off)
# before the confirmation is checked, and again at the answer: one
# begun before a redeploy that took passkeys out of `second` stores no
# key.
class SecurityKeyServedTest < Minitest::Test
    include WebSupport

    def test_a_security_key_is_refused_where_no_second_asks_it
        signed_in_as_alice
        assert_equal 404, asked
        assert_equal "security_key_off", reply["code"]
    end

    def test_a_security_key_is_registered_where_second_asks_it
        @given = { second: %w[passkey] }
        signed_in_as_alice
        assert_equal 200, asked
        assert_equal "discouraged",
                     reply.dig("data", "authenticatorSelection", "residentKey")
        made = WebAuthn::FakeClient.new(ORIGIN).create(challenge:)
        assert_equal 201, call(:post, "/passkeys", { credential: made })
        assert_equal [false],
                     Sesam::Passkeys.new(@store).of("alice").map(&:discoverable)
    end

    def test_a_security_key_answered_after_second_lost_it_is_refused
        @given = { second: %w[passkey] }
        signed_in_as_alice
        assert_equal 200, asked
        made = WebAuthn::FakeClient.new(ORIGIN).create(challenge:)
        app.set :test_settings, settings
        assert_refusal 404, "security_key_off",
                       call(:post, "/passkeys", { credential: made })
        assert_empty Sesam::Passkeys.new(@store).of("alice"),
                     "a key serving nothing was stored"
    end

    private

    def challenge = reply.dig("data", "challenge")

    def asked
        call(:post, "/passkeys/challenge",
             { current: PASSWORD, discoverable: false })
    end
end
