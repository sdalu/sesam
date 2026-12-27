# frozen_string_literal: true

require "web_support"

# A passkey confirms a change only where `proofs` offers passkeys: a
# way in (accept) is not a proof. Where passkeys sign in but confirm
# nothing, the confirmation's challenge says so by a code of its own,
# never passkey_off, which says no Passkey is configured at all.
class PasskeyNotOfferedTest < Minitest::Test
    include WebSupport

    def test_a_passkey_way_in_is_no_proof
        signed_in_as_alice
        assert_includes app.settings.sesam.accept.to_a, "passkey"
        assert_equal 404, call(:post, "/session/confirm/challenge")
        assert_equal "passkey_not_offered", reply["code"]
    end

    def test_no_passkey_at_all_is_still_passkey_off
        @given = { passkey: nil, accept: %w[key password] }
        signed_in_as_alice
        assert_equal 404, call(:post, "/session/confirm/challenge")
        assert_equal "passkey_off", reply["code"]
    end
end
