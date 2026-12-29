# frozen_string_literal: true

require "web_support"

# A change that cannot be made (a passkey that is not there, an app
# not set up) is said before the confirmation is checked: no proof is
# spent on it, and no guess counted.
class NoChangeNoProofTest < Minitest::Test
    include WebSupport

    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")

    def setup
        super
        @given = { second: %w[totp], totp: TOTP }
    end

    def test_a_passkey_not_there_spends_no_code
        secret = TOTP.generate
        Sesam::Totps.new(@store).enrol("bruno", TOTP.seal("bruno", secret))
        cookie = held("bruno")
        code = TOTP.code(secret, TOTP.step)
        assert_equal 404, call(:delete, "/passkeys/nothing", { totp: code },
                               **cookie)
        assert_equal "passkey_unknown", reply["code"]
        assert_equal 200, call(:post, "/confirm", { totp: code }, **cookie),
                     "the code was spent on a passkey not there"
    end

    def test_no_app_set_up_counts_no_guess
        cookie = held_with_password("alice")
        6.times do
            assert_refusal 404, "totp_none",
                           call(:delete, "/totp", { current: "wrong" },
                                **cookie)
        end
        assert_equal "totp_none", reply["code"]
        assert_equal 200, call(:post, "/confirm", { current: PASSWORD },
                               **cookie),
                     "guesses were counted on an app not set up"
    end

    private

    # `held`, once `name` has a password to confirm with.
    def held_with_password(name)
        users.password!(name, PASSWORD)
        held(name)
    end

    # The cookie of a session of `name`'s by passkey, given just now.
    def held(name)
        clear_cookies
        value = session.cookie_for(name, "/", how: "passkey",
                                              gens: gens_of(name))[:value]
        { "HTTP_COOKIE" => "__Host-sesam_session=#{value}" }
    end
end
