# frozen_string_literal: true

require "three_fronts"

# The credentials a registration excludes, on each front, for a user
# holding a passkey and a security key: a passkey's the passkeys alone,
# so that a security key can become one; a security key's them all,
# since a passkey answers wherever a security key does.
class PasskeyExcludedTest < Minitest::Test
    include ThreeFronts

    PASSKEY = "cGFzc2tleQ"
    KEY = "a2V5"

    WAYS = { second: %w[passkey],
             invitation: { sessions: :end, passkeys: :keep,
                           password_on_passkey: :keep } }.freeze

    def test_a_passkey_s_registration_excludes_the_passkeys_alone
        on_each do |front, cookie|
            assert_equal [PASSKEY], excluded(cookie, discoverable: true), front
        end
    end

    def test_a_security_key_s_excludes_them_all
        on_each do |front, cookie|
            assert_equal [KEY, PASSKEY],
                         excluded(cookie, discoverable: false).sort, front
        end
    end

    def test_an_invitation_keeping_them_excludes_the_passkeys_alone
        on_each do |front, _cookie|
            token = Sesam::Users.new(@store).invite("alice")
            got = call("POST", "/session/invite/challenge", { token: })
            assert_equal [PASSKEY], ids(got), front
        end
    end

    private

    # The block given each front, alice holding a passkey and a security
    # key there, and her session's cookie.
    def on_each
        on_fronts(->(*) { [200, {}, []] }, **WAYS) do |front|
            { PASSKEY => true, KEY => false }.each do |id, discoverable|
                Sesam::Passkeys.new(@store).add(
                    "alice", id:, discoverable:, label: nil,
                             public_key: "pk", sign_count: 0
                )
            end
            yield front, signed_with_a_key
        end
    end

    # A session of alice's as her two proofs give it.
    def signed_with_a_key
        gens = Sesam::Users.new(@store).gens("alice")
        given = settings.session.cookie_for("alice", "/",
                                            how: "password+passkey", gens:)
        "__Host-sesam_session=#{given[:value]}"
    end

    def excluded(cookie, discoverable:)
        ids(call("POST", "/passkeys/challenge",
                 { current: PASSWORD, discoverable: },
                 "HTTP_COOKIE" => cookie))
    end

    def ids(got)
        assert_equal 200, got.status, got.body
        JSON.parse(got.body).dig("data", "excludeCredentials").map { it["id"] }
    end
end
