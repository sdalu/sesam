# frozen_string_literal: true

require "web_support"

# One effective set of ways in: nothing advertised answers 404. With
# no Sesam::Passkey configured, passkeys are not accepted by default
# (and one named in `accept` is refused), the sign-in header names no
# passkey, and every passkey route, the listing and the deletion
# included, answers 404 passkey_off.
class PasskeyCapabilityTest < Minitest::Test
    include WebSupport

    def no_passkey(**) = settings(passkey: nil, accept: nil, **)

    def app
        @app ||= TestApp.build(no_passkey, @told, @profiles)
    end

    def test_passkeys_are_not_accepted_by_default_without_one
        assert_equal %w[key password], no_passkey.accept.to_a,
                     "passkeys accepted with no Passkey to verify them"
    end

    def test_an_accept_naming_passkeys_without_one_is_refused
        assert_raises(Sesam::Settings::Error) do
            settings(passkey: nil, accept: %w[key password passkey])
        end
    end

    def test_the_header_advertises_no_passkey
        assert_equal 401, call(:get, "/secret")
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
