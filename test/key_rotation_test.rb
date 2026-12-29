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
        session.held_from({ "HTTP_COOKIE" => "sesam_session=#{value}" }, "/",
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

    # A rotation in two deployments (docs/sessions.md): a process still
    # at the first, [old, new], reads what one at the second signs.
    def test_a_process_told_both_keys_reads_the_new_one
        value = cookie(Sesam::Session.new([NEW, OLD], lifetime: 3600))
        assert_equal "ann", held(Sesam::Session.new([OLD, NEW], lifetime: 3600),
                                 value)
        store = TestStore.fresh
        token = Sesam::Tokens.new([NEW, OLD])
                             .issue("ceremony.sign_in", "ann", store:, now: NOW)
        assert_equal "ann", read(Sesam::Tokens.new([OLD, NEW]), token,
                                 store)&.user
    end

    def test_a_process_told_both_keys_opens_what_the_new_one_sealed
        first, second = [[OLD, NEW], [NEW, OLD]].map do |keys|
            Sesam::Totp.new(keys, issuer: "app")
        end
        assert_equal "ABCDEFGH",
                     first.unseal("ann", second.seal("ann", "ABCDEFGH"))
    end

    def test_a_sealed_secret_names_its_key
        totp = Sesam::Totp.new([NEW, OLD], issuer: "app")
        version, id, = totp.seal("ann", "ABCDEFGH").split(".")
        assert_equal ["v2", 11], [version, id.size]
    end

    # A value of a format without a key id (v1: the same ciphertext, no
    # id) is no sealed value: sesam reads v2 alone, and none was ever
    # kept in a release.
    def test_a_secret_sealed_without_a_key_id_is_not_opened
        totp = Sesam::Totp.new(OLD, issuer: "app")
        _, _, *parts = totp.seal("ann", "ABCDEFGH").split(".")
        unnamed = ["v1", *parts].join(".")
        assert_nil totp.unseal("ann", unnamed), "a v1 value was opened"
        assert_nil totp.resealed("ann", unnamed), "a v1 value was resealed"
    end

    def test_no_secret_at_all_is_refused
        [[], [NEW, "short"], [NEW, nil]].each do |secret|
            assert_raises(ArgumentError) { Sesam::Session.new(secret, lifetime: 60, marked_for: 60) }
            assert_raises(ArgumentError) { Sesam::Totp.new(secret, issuer: "a") }
        end
    end
end
