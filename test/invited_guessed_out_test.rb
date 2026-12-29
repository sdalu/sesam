# frozen_string_literal: true

require "totp_held"

# A recovery link spent on a passkey, its user holding an app, refused
# for a wrong code: the refusal that runs out the link's guesses
# withdraws it, and still spends its ceremony alone and drops the
# ceremony's cookie, as every wrong code before it did.
class InvitedGuessedOutTest < Minitest::Test
    include TotpHeld

    def test_the_last_wrong_code_spends_the_ceremony_and_drops_its_cookie
        token = recovered
        (app.test_settings.limits.second_by_try - 1).times { refused(token) }
        spent = @store.count(:spent)
        refused(token)
        assert_equal [nil, true, spent + 1], last(token),
                     "withdrawn, cookie dropped, ceremony spent"
    end

    private

    # After the last refusal: the invitation, whether the ceremony's
    # cookie was dropped, and how many tokens are spent.
    def last(token)
        [users.invitation(token),
         /\A__Host-sesam_ceremony_invited=;.*max-age=0/.match?(
             last_response.headers["set-cookie"].to_s
         ),
         @store.count(:spent)]
    end

    # A recovery link mailed to alice: its token.
    def recovered
        @profiles["alice"] = { email: "alice@example.org" }
        call(:post, "/session/recover", { who: "alice" })
        @told.reverse.find { it[0] == :invited }.last
    end

    # A ceremony begun on `token`, then answered with a wrong code.
    def refused(token)
        call(:post, "/session/invite/challenge", { token: })
        challenge = reply.dig("data", "challenge")
        made = WebAuthn::FakeClient.new(ORIGIN).create(challenge:,
                                                       user_verified: true)
        call(:post, "/session/invite/passkey",
             { token:, credential: made, totp: wrong })
        assert_refusal 403, "second_refused"
    end
end
