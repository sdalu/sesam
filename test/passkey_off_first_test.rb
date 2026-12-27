# frozen_string_literal: true

require "web_support"

# With passkeys off, registering one is a route that is not there:
# POST /passkeys/challenge and POST /passkeys answer 404 passkey_off
# before anything else, the confirmation the body carries neither
# checked nor counted.
class PasskeyOffFirstTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { accept: %w[key password], passkey: nil }
        signed_in_as_alice
    end

    def test_the_challenge_is_off_before_its_confirmation
        status = call(:post, "/passkeys/challenge", { current: "wrong" })
        assert_equal [404, "passkey_off"], [status, reply["code"]],
                     "the confirmation was checked first"
        assert_equal 0, app.settings.sesam.throttle.size,
                     "a confirmation was counted"
    end

    def test_the_answer_is_off_before_anything
        status = call(:post, "/passkeys", { credential: {} })
        assert_equal [404, "passkey_off"], [status, reply["code"]],
                     "the answer was read first"
    end
end
