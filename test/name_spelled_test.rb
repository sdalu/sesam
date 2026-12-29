# frozen_string_literal: true

require "totp_held"

# A name given in another case than it is kept in binds nothing that
# then answers no one: a passkey's handle and names are made of the
# spelling kept, and an app, whose secret is sealed for the name given,
# is enrolled under that spelling alone.
class NameSpelledTest < Minitest::Test
    include WebSupport

    TOTP = TotpHeld::TOTP

    def setup
        super
        @keys = Sesam::Passkeys.new(@store)
        @passkey = Sesam::Passkey.new(ORIGIN)
        @totps = Sesam::Totps.new(@store)
    end

    def test_a_passkey_registered_in_another_case_signs_in
        options = @passkey.registration_for("Alice", @keys)
        assert_equal %w[alice alice],
                     [options.user.name, options.user.display_name]
        client = WebAuthn::FakeClient.new(ORIGIN)
        @passkey.register!("Alice", client.create(challenge: options.challenge,
                                                  user_verified: true),
                           options.challenge, @keys, label: nil)
        assert_equal "alice", signed_in(client, options.user.id)
    end

    def test_registering_for_no_user_is_refused
        assert_raises(Sesam::Users::Error) do
            @passkey.registration_for("carol", @keys)
        end
    end

    def test_an_app_enrolled_in_another_case_is_refused
        secret = TOTP.generate
        error = assert_raises(Sesam::Totps::Error) do
            @totps.enrol("Alice", TOTP.seal("Alice", secret))
        end
        assert_includes error.message, "alice"
        assert_equal 0, @store.count(:totps)
        enrolled = @totps.enrol(:alice, TOTP.seal(:alice, secret))
        assert_equal secret, TOTP.unseal(enrolled.user, enrolled.secret)
    end

    # Signed in by a name typed in another case, a user enrols an app
    # through sesam's routes under the name as kept.
    def test_the_routes_enrol_the_name_as_kept
        @given = { second: %w[totp], totp: TOTP }
        users.password!("alice", PASSWORD)
        call(:post, "/session/password", { name: "ALICE", password: PASSWORD })
        call(:post, "/totp/secret", { current: PASSWORD })
        secret, pending = reply["data"].values_at("secret", "pending")
        assert_equal 201, call(:post, "/totp",
                               { pending:,
                                 totp: TOTP.code(secret, TOTP.step) })
        assert_equal "alice", @totps.of("alice").user
    end

    private

    # Who `client`'s answer signs in, returning the user handle `id`.
    def signed_in(client, id)
        asked = @passkey.authentication
        handle = Base64.urlsafe_decode64(id)
        got = client.get(challenge: asked.challenge, user_verified: true,
                         user_handle: handle)
        @passkey.authenticate!(got, asked.challenge, @keys, stored: true)
    end
end
