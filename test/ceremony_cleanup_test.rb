# frozen_string_literal: true

require "web_support"

# A confirmation's refusal drops its ceremony's cookie once, whatever
# the cleanup that spends the ceremony alone (PasskeyProof#
# refused_spent!) finds: a ceremony already spent, which that cleanup
# finds closed, has its cookie dropped on the refusal answered all the
# same; a live one, which the answer read before it was refused, is
# dropped once, not again by the cleanup.
class CeremonyCleanupTest < Minitest::Test
    include WebSupport

    def setup
        super
        @client = WebAuthn::FakeClient.new(ORIGIN)
        signed_in_as_alice
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = @client.create(challenge: reply.dig("data", "challenge"),
                              user_verified: true)
        call(:post, "/passkeys", { credential: made, label: "phone" })
    end

    def test_a_spent_ceremony_s_cookie_is_dropped_on_a_malformed_answer
        challenge, held = begun
        confirmed(held, @client.get(challenge:, user_verified: true))
        assert_equal 200, last_response.status
        confirmed(held, "malformed")
        assert_equal [403, 1], [last_response.status, drops]
    end

    def test_a_live_ceremony_s_cookie_is_dropped_once_on_a_wrong_answer
        challenge, held = begun
        confirmed(held, @client.get(challenge:, user_verified: false))
        assert_equal [403, 1], [last_response.status, drops]
    end

    private

    # A confirmation's ceremony begun: its challenge and its cookie.
    def begun
        call(:post, "/session/confirm/challenge")
        [reply.dig("data", "challenge"),
         last_response.headers["set-cookie"][/__Host-sesam_ceremony=[^;]+/]]
    end

    # POST /confirm answering by `credential`, the ceremony's cookie
    # `held` sent.
    def confirmed(held, credential)
        set_cookie(held, URI("https://#{HOST}/"))
        call(:post, "/confirm", { credential: })
    end

    # How many Set-Cookie lines of the last answer drop the ceremony's.
    def drops
        lines = Array(last_response.headers["set-cookie"])
                .flat_map { it.split("\n") }
        lines.count { it.start_with?("__Host-sesam_ceremony=;") }
    end
end
