# frozen_string_literal: true

require "minitest/mock"

require "passkey_answers"
require "web_support"

# An answer the webauthn gem fails on with a class no list of its
# failures named (IndexError, RangeError: a field shorter or larger
# than it expects) is a refused passkey, never a 500: at sign-in 403
# passkey_refused, counted by address, the ceremony spent; at
# registration 422 passkey_not_registered, the ceremony spent too. The
# gem is made to raise them here: no real answer was found that does.
class PasskeyUnforeseenTest < Minitest::Test
    include PasskeyAnswers
    include WebSupport

    def setup
        super
        @client = WebAuthn::FakeClient.new(ORIGIN)
        signed_in_as_alice
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = created(@client)
        assert_equal 201, call(:post, "/passkeys", { credential: made })
        call(:delete, "/session")
    end

    def test_a_sign_in_the_gem_fails_on_is_refused
        got = answered
        status = failing(:verify_authentication, IndexError) do
            call(:post, "/session", { credential: got })
        end
        assert_equal [403, "passkey_refused"], [status, reply["code"]],
                     "an answer the gem failed on was not refused"
        assert_refusal 422, "ceremony_closed",
                       call(:post, "/session", { credential: got }),
                       "the ceremony was not spent"
    end

    def test_a_refused_sign_in_is_counted
        key = "passkey:#{WAN}"
        failing(:verify_authentication, RangeError) do
            call(:post, "/session", { credential: answered })
        end
        throttle = app.settings.sesam.throttle
        refute_nil throttle.retry_in(key, 1), "the refusal was not counted"
    end

    def test_a_registration_the_gem_fails_on_is_not_registered
        signed_in_as_alice
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = created(WebAuthn::FakeClient.new(ORIGIN))
        status = failing(:verify_registration, RangeError) do
            call(:post, "/passkeys", { credential: made })
        end
        assert_equal [422, "passkey_not_registered"], [status, reply["code"]],
                     "an answer the gem failed on was not refused"
    end

    private

    # The block's value, the relying party's `method` raising `error`.
    def failing(method, error, &)
        party = app.settings.sesam.passkey.instance_variable_get(:@party)
        party.stub(method, ->(*, **) { raise error, "out of range" }, &)
    end
end
