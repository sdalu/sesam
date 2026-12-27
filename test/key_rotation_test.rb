# frozen_string_literal: true

require "test_helper"

# A secret rotated: Session, its Tokens and Totp take [current,
# *previous]; what they make is under the current one, what they read
# may be under any, and a TOTP secret sealed under a previous one is
# resealed under the current one.
class KeyRotationTest < Minitest::Test
    OLD = "o" * 32
    NEW = "n" * 32
    NOW = Time.at(1_900_000_000)
    GENS = Sesam::Users::Gens.new(sessions: "s" * 16, given: "g" * 16,
                                  ways: "w" * 16)

    def cookie(session)
        session.cookie_for("ann", "/", how: "as", by: "bob", gens: GENS,
                                       now: NOW)[:value]
    end

    def held(session, value)
        session.held_from({ "HTTP_COOKIE" => "sesam_session=#{value}" },
                          now: NOW)&.name
    end

    def read(tokens, token, store)
        tokens.read("ceremony.sign_in", token, store:, now: NOW)
    end

    def test_a_cookie_of_the_previous_key_is_still_read
        rotated = Sesam::Session.new([NEW, OLD], lifetime: 3600)
        value = cookie(Sesam::Session.new(OLD, lifetime: 3600))
        assert_equal "ann", held(rotated, value),
                     "a cookie of the previous key was refused"
    end

    def test_a_new_cookie_is_signed_by_the_current_key
        value = cookie(Sesam::Session.new([NEW, OLD], lifetime: 3600))
        assert_equal "ann", held(Sesam::Session.new(NEW, lifetime: 3600),
                                 value)
        assert_nil held(Sesam::Session.new(OLD, lifetime: 3600), value),
                   "a new cookie was signed by the previous key"
    end

    def test_a_token_of_the_previous_key_is_still_read
        store = TestStore.fresh
        token = Sesam::Tokens.new(OLD).issue("ceremony.sign_in", "ann",
                                             store:, now: NOW)
        rotated = Sesam::Tokens.new([NEW, OLD])
        assert_equal "ann", read(rotated, token, store)&.user,
                     "a token of the previous key was refused"
        made = rotated.issue("ceremony.sign_in", "ann", store:, now: NOW)
        assert_nil read(Sesam::Tokens.new(OLD), made, store),
                   "a new token was signed by the previous key"
    end

    def test_a_totp_sealed_under_the_previous_key_opens_and_is_resealed
        sealed = Sesam::Totp.new(OLD, issuer: "app").seal("ann", "ABCDEFGH")
        rotated = Sesam::Totp.new([NEW, OLD], issuer: "app")
        assert_equal "ABCDEFGH", rotated.unseal("ann", sealed)
        resealed = rotated.resealed("ann", sealed)
        current = Sesam::Totp.new(NEW, issuer: "app")
        assert_equal "ABCDEFGH", current.unseal("ann", resealed),
                     "the secret was not resealed under the current key"
        assert_nil rotated.resealed("ann", resealed),
                   "a secret sealed under the current key was resealed"
    end

    def test_a_sealed_secret_names_its_key
        totp = Sesam::Totp.new([NEW, OLD], issuer: "app")
        version, id, = totp.seal("ann", "ABCDEFGH").split(".")
        assert_equal ["v2", 11], [version, id.size]
    end

    # A secret sealed before keys had ids (v1: the same ciphertext, no
    # id) opens under whichever key it is, and is resealed.
    def test_a_secret_sealed_without_a_key_id_opens_and_is_resealed
        totp = Sesam::Totp.new(OLD, issuer: "app")
        _, _, *parts = totp.seal("ann", "ABCDEFGH").split(".")
        unnamed = ["v1", *parts].join(".")
        rotated = Sesam::Totp.new([NEW, OLD], issuer: "app")
        assert_equal "ABCDEFGH", rotated.unseal("ann", unnamed)
        assert_equal "v2", rotated.resealed("ann", unnamed).split(".").first
    end

    def test_no_secret_at_all_is_refused
        [[], [NEW, "short"], [NEW, nil]].each do |secret|
            assert_raises(ArgumentError) { Sesam::Session.new(secret, lifetime: 60) }
            assert_raises(ArgumentError) { Sesam::Totp.new(secret, issuer: "a") }
        end
    end
end
