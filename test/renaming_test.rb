# frozen_string_literal: true

require "totp_held"

# A user renamed by the sample docs/users.md gives (Renaming a user),
# run as it is written: they sign in under the new name, keep their API
# keys and the invitation open, and set up again what the old name
# bound, a passkey and an app.
class RenamingTest < Minitest::Test
    include TotpHeld

    GUIDE = File.read(File.expand_path("../docs/users.md", __dir__))

    # The section's first Ruby sample, its last call left out.
    SAMPLE = GUIDE[/^#### Renaming a user\n.*?^```ruby\n(.*?)^```/m, 1]
             .to_s[/^def rename.*?^end\n/m]

    class_eval(SAMPLE, "docs/users.md") if SAMPLE

    def test_a_password_signs_in_and_an_app_is_set_up_again
        users.password!("alice", PASSWORD)
        rename(@store, "alice", "alix")
        assert_equal 200, password("alix"), "a second step was asked"
        assert_equal 201, app_set_up
        assert_equal 202, password("alix")
        pending = reply.dig("data", "pending")
        assert_equal 200, call(:post, "/session/second",
                               { pending:, totp: code(1) })
    end

    # Their only way in a passkey: an invitation brings them back, the
    # device they had not excluded.
    def test_a_passkey_is_registered_again_by_an_invitation
        client = WebAuthn::FakeClient.new(ORIGIN)
        spent(users.invite("alice"), client)
        rename(@store, "alice", "alix")
        assert_equal 0, @store.count(:passkeys)
        spent(users.invite("alix"), client)
        assert_equal 200, passkey(client, "alix")
    end

    def test_an_invitation_open_and_a_key_stay_theirs
        token = users.invite("alice")
        rename(@store, "alice", "alix")
        assert_equal "alix", users.key_owner(ALICE)
        assert_equal 200, call(:post, "/session/invite",
                               { token:, password: PASSWORD })
        assert_equal 200, password("alix")
    end

    # The new row beside the old one would take its name_key: refused,
    # nothing changed; by a third name, it goes through.
    def test_a_rename_by_case_alone_goes_through_a_third_name
        users.password!("alice", PASSWORD)
        assert_raises(Sesam::Conflict) { rename(@store, "alice", "Alice") }
        assert_equal [1, "alice"], [@store.count(:totps), users.named("alice")]
        rename(@store, "alice", "alice-renamed")
        rename(@store, "alice-renamed", "Alice")
        assert_equal "Alice", users.named("alice")
        assert_equal 200, password("alice")
    end

    # The application's own rows are moved in the block, while both
    # users are there; a name no user may have moves nothing.
    def test_the_block_runs_between_the_two
        there = nil
        rename(@store, "alice", "alix") { there = users.names }
        assert_equal %w[alice alix bruno], there
        assert_raises(Sesam::Users::Error) { rename(@store, "alix", "a b") }
        assert_equal %w[alix bruno], users.names
    end

    private

    def password(name)
        call(:post, "/session/password", { name:, password: PASSWORD })
    end

    # An app set up by the caller signed in, its secret @secret.
    def app_set_up
        call(:post, "/totp/secret", { current: PASSWORD })
        @secret, pending = reply["data"].values_at("secret", "pending")
        call(:post, "/totp", { pending:, totp: code })
    end

    # `token` spent on a passkey of `client`, none excluded.
    def spent(token, client)
        call(:post, "/session/invite/challenge", { token: })
        assert_empty reply.dig("data", "excludeCredentials")
        assert_equal 201, call(:post, "/session/invite/passkey",
                               { token:, credential: created(client) })
    end

    # Signing in with the passkey `client` registered for `name`, the
    # one of an old name, which it still holds, not chosen.
    def passkey(client, name)
        call(:post, "/session/challenge")
        user_handle = OpenSSL::Digest.digest("SHA256", "sesam/#{name}")
        allow_credentials = Sesam::Passkeys.new(@store).of(name).map(&:id)
        call(:post, "/session",
             { credential: client.get(challenge: reply.dig("data", "challenge"),
                                      user_verified: true, user_handle:,
                                      allow_credentials:) })
    end
end
