# frozen_string_literal: true

require "web_support"

# What a user holds of a kind the settings no longer declare (an app
# with no list naming totp, passkeys with no passkey given, API keys
# with api_keys false, a password with sign_in not naming it): an
# administrator's invitation drops it, so that it does not come back
# once the kind is declared again; a recovery link is refused while its
# user holds an app it cannot ask (403 recovery_unavailable, at the
# check, at the passkey's challenge and at the spend), so that the
# mailbox alone never takes it off: an administrator's invitation is
# the way.
class KindsUndeclaredTest < Minitest::Test
    include WebSupport

    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")

    def test_an_administrator_s_invitation_drops_an_app_undeclared
        enrolled
        assert_equal 200, spent(users.invite("alice"))
        assert_nil Sesam::Totps.new(@store).of("alice"), "the app was kept"
    end

    def test_an_administrator_s_invitation_drops_passkeys_undeclared
        @given = { sign_in: %w[password], passkey: nil }
        Sesam::Passkeys.new(@store).add("alice", id: "old", public_key: "pk",
                                                 sign_count: 0, label: "lost")
        assert_equal 200, spent(users.invite("alice"))
        assert_empty Sesam::Passkeys.new(@store).of("alice"),
                     "the passkeys were kept"
    end

    def test_an_administrator_s_invitation_drops_a_password_undeclared
        users.password!("alice", PASSWORD)
        @given = { sign_in: %w[passkey] }
        token = users.invite("alice")
        client = WebAuthn::FakeClient.new(ORIGIN)
        call(:post, "/session/invite/challenge", { token: })
        made = created(client)
        assert_equal 201, call(:post, "/session/invite/passkey",
                               { token:, credential: made })
        refute users.password?("alice"), "the password was kept"
    end

    def test_an_administrator_s_invitation_drops_keys_undeclared
        @given = { api_keys: false }
        assert_equal 200, spent(users.invite("alice"))
        assert_equal 0, @store.count(:user_keys, user: "alice"),
                     "the keys were kept"
    end

    def test_a_recovery_link_over_an_app_undeclared_is_refused_at_check
        enrolled
        @given = { recovery: {} }
        token = users.invite("alice", recovery: true)
        assert_unavailable call(:post, "/session/invite/check", { token: })
    end

    def test_a_recovery_link_over_an_app_undeclared_is_refused_at_spend
        enrolled
        @given = { recovery: {} }
        token = users.invite("alice", recovery: true)
        assert_unavailable spent(token)
        refute_nil users.invitation(token), "the link was spent"
        refute_nil Sesam::Totps.new(@store).of("alice"), "the app was dropped"
        refute users.password?("alice"), "the link set a password"
    end

    def test_a_recovery_link_over_an_app_undeclared_is_refused_at_challenge
        enrolled
        @given = { recovery: {} }
        token = users.invite("alice", recovery: true)
        assert_unavailable call(:post, "/session/invite/challenge", { token: })
    end

    def test_a_recovery_link_without_an_app_is_spent
        @given = { recovery: {} }
        assert_equal 200, spent(users.invite("alice", recovery: true))
    end

    private

    # alice holding an app, enrolled where totp was declared.
    def enrolled
        sealed = TOTP.seal("alice", TOTP.generate)
        Sesam::Totps.new(@store).enrol("alice", sealed)
    end

    def spent(token)
        call(:post, "/session/invite", { token:, password: "z" * 12 })
    end

    def assert_unavailable(status)
        assert_equal 403, status
        assert_equal "recovery_unavailable", reply["code"]
        assert_equal({ "by" => "totp" }, reply["values"])
    end
end
