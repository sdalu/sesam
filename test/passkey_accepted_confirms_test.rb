# frozen_string_literal: true

require "web_support"

# A passkey accepted as a way in confirms a change, as an accepted
# password does: `proofs` need not offer it. Its challenge opens where
# passkeys are accepted, a passkey alone asked names its field, and
# its user must be verified there as anywhere a passkey confirms.
class PasskeyAcceptedConfirmsTest < Minitest::Test
    include WebSupport

    def setup
        super
        @client = WebAuthn::FakeClient.new(ORIGIN)
    end

    def test_the_challenge_opens_where_passkeys_are_accepted
        signed_in_as_alice
        assert_empty app.settings.sesam.proofs.kinds
        assert_equal 200, call(:post, "/session/confirm/challenge"),
                     "no challenge where passkeys are only accepted"
    end

    def test_no_passkey_at_all_is_still_passkey_off
        @given = { passkey: nil, accept: %w[key password] }
        signed_in_as_alice
        assert_equal 404, call(:post, "/session/confirm/challenge")
        assert_equal "passkey_off", reply["code"]
    end

    def test_a_password_user_is_told_both
        signed_in_with_a_passkey
        call(:get, "/session")
        assert_equal %w[password passkey], reply.dig("data", "confirm"),
                     "an accepted passkey is not told as confirming"
    end

    def test_a_passkey_only_user_is_told_the_passkey
        passkey_only
        call(:get, "/session")
        assert_equal %w[passkey], reply.dig("data", "confirm"),
                     "a passkey-only user is not told the passkey"
    end

    def test_an_accepted_passkey_confirms
        signed_in_with_a_passkey
        assert_equal 200, confirm_by_passkey(verified: true),
                     "an accepted passkey does not confirm"
        assert_equal "alice", reply.dig("data", "name")
    end

    def test_its_user_must_be_verified
        signed_in_with_a_passkey
        assert_equal 403, confirm_by_passkey(verified: false)
        assert_equal "second_refused", reply["code"]
    end

    # A passkey alone asked names its field, as a password alone does.
    def test_a_sole_passkey_missing_names_its_field
        passkey_only
        assert_equal 403, call(:post, "/confirm", {})
        assert_equal ["confirmation_required", "credential",
                      { "by" => "passkey" }],
                     reply.values_at("code", "field", "values"),
                     "a sole missing passkey is not named"
    end

    private

    def signed_in_with_a_passkey
        signed_in_as_alice
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        call(:post, "/passkeys", { credential: created(@client) })
    end

    # alice's password taken off once her passkey is registered: a
    # passkey-only user, signed in by it.
    def passkey_only
        signed_in_with_a_passkey
        users.unpassword!("alice")
        call(:post, "/session/challenge")
        got = @client.get(challenge: reply.dig("data", "challenge"),
                          user_verified: true)
        call(:post, "/session", { credential: got })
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
