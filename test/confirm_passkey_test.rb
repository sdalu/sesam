# frozen_string_literal: true

require "web_support"

# A passkey of the user's own confirms a change (sesam_confirm!) where
# passkeys are a proof, its user verified by the authenticator; the
# application chooses which proofs confirm.
class ConfirmPasskeyTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { second: %w[passkey] }
        @client = WebAuthn::FakeClient.new(ORIGIN)
        signed_in_as_alice
        register
    end

    def test_the_page_is_told_both
        call(:get, "/session")
        assert_equal %w[password passkey], reply.dig("data", "confirm")
    end

    def test_a_verified_passkey_confirms
        assert_equal 200, confirm_by_passkey(verified: true)
        assert_equal "alice", reply.dig("data", "name")
    end

    # The device alone is what a browser left open already is.
    def test_a_passkey_not_verifying_its_user_is_refused
        assert_equal 403, confirm_by_passkey(verified: false)
        assert_equal "passkey_refused", reply["code"]
    end

    def test_none_given_says_both
        assert_refusal 403, "confirmation_required", call(:post, "/confirm", {})
        assert_equal [nil, { "by" => "password passkey" }],
                     reply.values_at("field", "values")
    end

    # The application decides: a passkey alone, and the password is no
    # longer enough.
    def test_the_application_chooses_the_proofs
        app.define_method(:sesam_confirm_by) { |*| %w[passkey] }
        assert_equal 403, call(:post, "/confirm", { current: PASSWORD })
        assert_equal "confirmation_required", reply["code"]
        assert_equal 200, confirm_by_passkey(verified: true)
    end

    # Confirmed by a passkey, a second one registers in the same call:
    # the confirmation's cookie spent, the registration's set.
    def test_a_passkey_confirms_another
        assertion = asserted(verified: true)
        assert_equal 200, call(:post, "/passkeys/challenge",
                               { credential: assertion })
        other = WebAuthn::FakeClient.new(ORIGIN)
        made = other.create(challenge: reply.dig("data", "challenge"),
                            user_verified: true)
        assert_equal 201, call(:post, "/passkeys", { credential: made })
    end

    private

    def register
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = @client.create(challenge: reply.dig("data", "challenge"),
                              user_verified: true)
        call(:post, "/passkeys", { credential: made, label: "phone" })
    end

    def asserted(verified:)
        call(:post, "/session/confirm/challenge")
        @client.get(challenge: reply.dig("data", "challenge"),
                    user_verified: verified)
    end

    def confirm_by_passkey(verified:)
        call(:post, "/confirm", { credential: asserted(verified:) })
    end
end
