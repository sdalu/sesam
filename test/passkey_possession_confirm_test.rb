# frozen_string_literal: true

require "web_support"

# A security key registered for possession (discoverable false) is
# not asked to confirm a change, whichever list names passkey: nothing it
# records says it verifies its user, which a confirmation's assertion
# must. Its user falls to what else they can give; as a second proof
# after a password it is still asked, possession being enough there.
class PasskeyPossessionConfirmTest < Minitest::Test
    include WebSupport

    def test_a_security_key_is_not_asked_beside_a_password
        with_a_key_kept
        assert_equal %w[password], told_confirm,
                     "a security key was asked to confirm"
    end

    def test_a_security_key_alone_leaves_a_fresh_sign_in
        with_a_key_kept
        users.unpassword!("alice")
        assert_equal %w[fresh], told_confirm,
                     "a security key was asked to confirm"
    end

    def test_offered_it_is_not_asked_to_confirm_either
        @given = { second: %w[passkey] }
        with_a_security_key
        assert_equal %w[password], told_confirm,
                     "a security key offered was asked to confirm"
    end

    def test_offered_it_is_still_a_second_proof
        @given = { second: %w[passkey] }
        with_a_security_key
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        assert_equal %w[passkey], reply.dig("data", "second"),
                     "a security key was no longer a second proof"
    end

    private

    def with_a_security_key
        signed_in_as_alice
        call(:post, "/passkeys/challenge",
             { current: PASSWORD, discoverable: false })
        made = WebAuthn::FakeClient.new(ORIGIN)
                                   .create(challenge: reply.dig("data",
                                                                "challenge"))
        call(:post, "/passkeys", { credential: made })
    end

    # alice holding a security key kept from when passkeys were asked
    # second, which registers none where they are not (and signed in
    # by her password alone).
    def with_a_key_kept
        users.password!("alice", PASSWORD)
        Sesam::Passkeys.new(@store).add("alice", id: "key", public_key: "pk",
                                                 sign_count: 0, label: nil,
                                                 discoverable: false)
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
    end

    def told_confirm
        call(:get, "/session")
        reply.dig("data", "confirm")
    end
end
