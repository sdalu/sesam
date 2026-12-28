# frozen_string_literal: true

require "web_support"

# The register ceremony is spent in the Change of what it proves (POST
# /passkeys): a registration the application rolls back leaves it as
# it was, so the same answer, sent again with its cookie, is refused as
# the rollback again, not as a ceremony already spent.
class RegisterCeremonyChangeTest < Minitest::Test
    include WebSupport

    def setup
        super
        signed_in_as_alice
        hooks.define_method(:changed) { |_ctx, _name, store| store.rollback! }
    end

    def test_a_registration_rolled_back_keeps_its_ceremony
        ceremony, made = begun
        2.times do
            set_cookie(ceremony, URI("https://#{HOST}/"))
            call(:post, "/passkeys", { credential: made })
            assert_equal [409, "change_refused"],
                         [last_response.status, reply["code"]],
                         "the ceremony spent by a rolled-back registration"
        end
    end

    private

    # A register ceremony begun: its cookie, and the authenticator's
    # answer.
    def begun
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        ceremony = last_response.headers["set-cookie"][/sesam_ceremony=[^;]+/]
        challenge = reply.dig("data", "challenge")
        [ceremony, WebAuthn::FakeClient.new(ORIGIN).create(challenge:,
                                                           user_verified: true)]
    end
end
