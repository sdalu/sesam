# frozen_string_literal: true

require "test_helper"

# What holds key material keeps its own frozen copy, taken when it is
# made: the caller's buffer changed later changes nothing, and inspect
# shows no key material.
class KeyMaterialKeptTest < Minitest::Test
    NOW = Time.at(1_900_000_000)
    GENS = Sesam::Users::Gens.new(sessions: "s" * 16, given: "g" * 16,
                                  ways: "w" * 16)

    def buffer = +("s" * 40)

    def test_tokens_keep_their_own_secret
        secret = buffer
        tokens = Sesam::Tokens.new(secret)
        before = tokens.digest("code.second", "123456")
        secret.replace("t" * 40)
        assert_equal before, tokens.digest("code.second", "123456"),
                     "the caller's buffer changed the tokens' secret"
    end

    def test_a_session_keeps_its_own_secret
        secret = buffer
        session = Sesam::Session.new(secret, lifetime: 3600)
        value = session.cookie_for("ann", "/", how: "as", by: "bob",
                                               gens: GENS, now: NOW)[:value]
        secret.replace("t" * 40)
        held = session.held_from({ "HTTP_COOKIE" => "sesam_session=#{value}" },
                                 now: NOW)
        assert_equal "ann", held&.name,
                     "the caller's buffer changed the session's secret"
    end

    def test_a_totp_keeps_its_own_secret
        secret = buffer
        totp = Sesam::Totp.new(secret, issuer: "Here")
        sealed = totp.seal("ann", "JBSWY3DPEHPK3PXP")
        secret.replace("t" * 40)
        assert_equal "JBSWY3DPEHPK3PXP", totp.unseal("ann", sealed),
                     "the caller's buffer changed the totp's secret"
    end

    def test_inspect_shows_no_key_material
        secret = "s" * 40
        made = [Sesam::Tokens.new(secret),
                Sesam::Session.new(secret, lifetime: 3600),
                Sesam::Totp.new(secret, issuer: "Here")]
        made.each do |object|
            assert_equal "#<#{object.class}>", object.inspect,
                         "#{object.class}#inspect shows its state"
        end
    end
end
