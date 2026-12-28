# frozen_string_literal: true

require "web_support"

# A security key (registered `discoverable: false`) proves possession
# alone: it signs no one in and confirms nothing, and serves only as a
# second proof. Where `second` names no passkey it would serve for
# nothing, so its registration is refused (404 security_key_off)
# before the confirmation is checked.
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
    end

    private

    def asked
        call(:post, "/passkeys/challenge",
             { current: PASSWORD, discoverable: false })
    end
end
