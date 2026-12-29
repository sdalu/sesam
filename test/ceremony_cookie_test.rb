# frozen_string_literal: true

require "passkey_answers"
require "web_support"

# A passkey ceremony's cookie is a token of its kind's own purpose
# (ceremony.KIND, Settings#tokens) carrying the challenge: under a key
# of its kind's, so that no session, nor another kind's ceremony,
# passes for it; bound to its user's sessions, so that ending them ends
# a ceremony begun.
class CeremonyCookieTest < Minitest::Test
    include WebSupport

    def setup
        super
        @client = WebAuthn::FakeClient.new(ORIGIN)
    end

    def test_a_sign_in_ceremony_carries_its_challenge_as_a_token
        call(:post, "/session/challenge")
        challenge = reply.dig("data", "challenge")
        found = settings.tokens.read("ceremony.sign_in", ceremony_cookie,
                                     store: @store)
        assert_equal challenge, found&.data, "the cookie is no ceremony token"
    end

    def test_a_registration_ends_with_its_user_s_sessions
        signed_in_as_alice
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = @client.create(challenge: reply.dig("data", "challenge"),
                              user_verified: true)
        users.end_sessions!("alice")
        assert_equal 422, call(:post, "/passkeys", { credential: made },
                               "HTTP_COOKIE" => both_cookies)
        assert_equal "ceremony_closed", reply["code"]
        assert_empty @store.all(:passkeys), "a ceremony outlived its sessions"
    end

    private

    def ceremony_cookie
        last_response.headers["set-cookie"][
            /__Host-sesam_ceremony_sign_in=([^;]+)/, 1
        ]
    end

    # The new session of alice's beside the ceremony begun under the
    # old one.
    def both_cookies
        name = "__Host-sesam_ceremony_register"
        begun = rack_mock_session.cookie_jar[name]
        "#{cookie_env("alice")["HTTP_COOKIE"]}; #{name}=#{begun}"
    end
end
