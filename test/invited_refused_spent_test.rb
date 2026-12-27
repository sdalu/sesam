# frozen_string_literal: true

require "web_support"

# An invitation's passkey ceremony is spent once, whatever the answer
# (POST /session/invite/passkey): one verification refuses spends it on
# its own, as a registration's does, and leaves the invitation open.
class InvitedRefusedSpentTest < Minitest::Test
    include WebSupport

    def test_a_refused_answer_spends_the_invitation_s_ceremony
        token, ceremony, made = begun
        2.times do
            set_cookie(ceremony, URI("https://#{HOST}/"))
            call(:post, "/session/invite/passkey", { token:, credential: made })
        end
        assert_equal [422, "ceremony_closed"],
                     [last_response.status, reply["code"]],
                     "a refused answer left its ceremony open"
        refute_nil users.invitation(token), "the invitation was spent"
    end

    private

    # An invitation's ceremony begun: its token, its cookie, and an
    # answer to another challenge than its own, which verification
    # refuses.
    def begun
        token = users.invite("alice")
        call(:post, "/session/invite/challenge", { token: })
        ceremony = last_response.headers["set-cookie"][/sesam_ceremony=[^;]+/]
        other = Base64.urlsafe_encode64("x" * 32, padding: false)
        made = WebAuthn::FakeClient.new(ORIGIN).create(challenge: other,
                                                       user_verified: true)
        [token, ceremony, made]
    end
end
