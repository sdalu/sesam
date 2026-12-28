# frozen_string_literal: true

require "web_support"

# Where a second step asks a passkey (Settings#second), a recovery link
# adds no passkey while its user holds one, a security key included: a
# passkey signs in alone, and the mailbox would pass over the password
# and the key. Its challenge and its answer are refused, 403
# recovery_passkey_held, the link still open for a password. An
# administrator's invitation still adds one, and a user holding none
# still spends a link on one.
class RecoveryPasskeyHeldTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { recovery: {}, second: %w[passkey] }
        @client = WebAuthn::FakeClient.new(ORIGIN)
    end

    def test_a_recovery_link_s_challenge_is_refused_to_a_holder
        security_key_of_alice
        token = users.invite("alice", recovery: true)
        assert_equal 403, call(:post, "/session/invite/challenge", { token: })
        assert_equal "recovery_passkey_held", reply["code"]
    end

    def test_a_recovery_link_adds_no_passkey_beside_a_held_one
        security_key_of_alice
        token = users.invite("alice", recovery: true)
        assert_equal 403, call(:post, "/session/invite/passkey",
                               { token:, credential: {} })
        assert_equal "recovery_passkey_held", reply["code"]
        refute_nil users.invitation(token), "the invitation was spent"
        assert_equal 1, Sesam::Passkeys.new(@store).of("alice").size
    end

    def test_an_administrator_s_invitation_adds_one
        security_key_of_alice
        token = users.invite("alice")
        made = ceremony(token)
        assert_equal 201, call(:post, "/session/invite/passkey",
                               { token:, credential: made })
    end

    def test_a_user_holding_none_spends_a_link_on_one
        token = users.invite("alice", recovery: true)
        made = ceremony(token)
        assert_equal 201, call(:post, "/session/invite/passkey",
                               { token:, credential: made })
    end

    private

    # A security key of alice's (discoverable false), as a
    # registration keeps it.
    def security_key_of_alice
        Sesam::Passkeys.new(@store).add("alice", id: "a2V5", public_key: "k",
                                                 sign_count: 0, label: nil,
                                                 discoverable: false)
    end

    # The invitation's passkey ceremony begun: @client's answer.
    def ceremony(token)
        assert_equal 200, call(:post, "/session/invite/challenge", { token: })
        created(@client)
    end
end
