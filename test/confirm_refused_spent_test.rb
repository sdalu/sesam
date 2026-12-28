# frozen_string_literal: true

require "web_support"

# A passkey's answer refused at a confirmation spends its ceremony on
# its own, as a registration's and an invitation's do: the change it
# would have confirmed rolls back, the ceremony does not, so that its
# cookie, saved, cannot try again.
class ConfirmRefusedSpentTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { second: %w[passkey] }
        @client = WebAuthn::FakeClient.new(ORIGIN)
        signed_in_as_alice
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = @client.create(challenge: reply.dig("data", "challenge"),
                              user_verified: true)
        call(:post, "/passkeys", { credential: made, label: "phone" })
        @id = Sesam::Passkeys.new(@store).of("alice").first.id
    end

    def test_a_refused_confirmation_spends_its_ceremony
        twice(:post, "/confirm")
        assert_equal [422, "ceremony_closed"],
                     [last_response.status, reply["code"]],
                     "a refused confirmation left its ceremony open"
    end

    def test_a_refused_change_s_confirmation_spends_its_ceremony
        twice(:delete, "/passkeys/#{@id}")
        assert_equal [422, "ceremony_closed"],
                     [last_response.status, reply["code"]],
                     "a refused confirmation left its ceremony open"
        refute_empty Sesam::Passkeys.new(@store).of("alice")
    end

    private

    # A confirmation's ceremony begun, answered unverified (refused),
    # then, its cookie sent again, answered verified.
    def twice(verb, path)
        call(:post, "/session/confirm/challenge")
        challenge = reply.dig("data", "challenge")
        held = last_response.headers["set-cookie"][/sesam_ceremony=[^;]+/]
        [false, true].each do |verified|
            set_cookie(held, URI("https://#{HOST}/"))
            credential = @client.get(challenge:, user_verified: verified)
            call(verb, path, { credential: })
        end
    end
end
