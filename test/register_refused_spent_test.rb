# frozen_string_literal: true

require "web_support"

# A register ceremony is spent once, whatever the answer (POST
# /passkeys): an answer verification refuses spends it on its own, so
# that its cookie, saved, cannot try again for as long as the token
# lasts; one kept spends it inside the Change it proves.
class RegisterRefusedSpentTest < Minitest::Test
    include WebSupport

    def setup
        super
        signed_in_as_alice
    end

    def test_a_refused_answer_spends_its_ceremony
        ceremony, made = begun
        2.times do
            set_cookie(ceremony, URI("https://#{HOST}/"))
            call(:post, "/passkeys", { credential: made })
        end
        assert_equal [422, "ceremony_closed"],
                     [last_response.status, reply["code"]],
                     "a refused answer left its ceremony open"
    end

    def test_the_first_refusal_is_said_as_such
        ceremony, made = begun
        set_cookie(ceremony, URI("https://#{HOST}/"))
        call(:post, "/passkeys", { credential: made })
        assert_equal [422, "passkey_not_registered"],
                     [last_response.status, reply["code"]]
    end

    private

    # A register ceremony begun: its cookie, and an answer to another
    # challenge than its own, which verification refuses.
    def begun
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        ceremony = last_response.headers["set-cookie"][/sesam_ceremony=[^;]+/]
        other = Base64.urlsafe_encode64("x" * 32, padding: false)
        [ceremony, WebAuthn::FakeClient.new(ORIGIN).create(challenge: other,
                                                           user_verified: true)]
    end
end
