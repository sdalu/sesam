# frozen_string_literal: true

require "web_support"

# One effective set of ways in: nothing advertised answers 404. With
# no Sesam::Passkey configured, passkeys named in a list are refused,
# the sign-in header names no passkey, and every passkey route, the
# listing and the deletion included, answers 404 passkey_off.
class PasskeyCapabilityTest < Minitest::Test
    include WebSupport

    def no_passkey(**) = settings(passkey: nil, sign_in: %w[password], **)

    def app
        @app ||= TestApp.build(no_passkey, @told, @profiles)
    end

    def test_a_sign_in_naming_passkeys_without_one_is_refused
        assert_raises(Sesam::Settings::Error) do
            settings(passkey: nil, sign_in: %w[password passkey])
        end
    end

    def test_the_header_advertises_no_passkey
        assert_refusal 401, "sign_in_required", call(:get, "/secret")
        assert_equal "password", last_response.headers["X-App-Sign-In"],
                     "the header advertised a route answering 404"
    end

    def test_the_listing_answers_not_found
        signed_in_as_alice
        assert_equal 404, call(:get, "/passkeys"),
                     "the listing answered with no Passkey configured"
        assert_equal "passkey_off", reply["code"]
    end

    def test_the_deletion_answers_not_found
        signed_in_as_alice
        assert_equal 404, call(:delete, "/passkeys/abc",
                               { password: PASSWORD }),
                     "the deletion answered with no Passkey configured"
        assert_equal "passkey_off", reply["code"]
    end
end
