# frozen_string_literal: true

require "web_support"

# A confirmation opens the store once and serves every check from it
# (the proofs the caller can give, the one given): an application
# whose store is a lock that cannot be taken twice by one request
# (Settings' store callable) still confirms by password, by app and by
# passkey, and changes a password.
class ConfirmStoreOnceTest < Minitest::Test
    include WebSupport

    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")
    NEW = "a new password, long enough"

    def setup
        super
        @strict = false
        @given = { store: locked, second: %w[passkey totp], totp: TOTP }
        @client = WebAuthn::FakeClient.new(ORIGIN)
        hooks.define_method(:confirm_by) do |_ctx, _name, usable, _purpose|
            usable - %w[code fresh]
        end
        prepared
        @strict = true
    end

    def test_a_password_confirms
        assert_equal 200, call(:post, "/confirm", { current: PASSWORD })
    end

    def test_an_app_confirms
        assert_equal 200, call(:post, "/confirm",
                               { totp: TOTP.code(@secret, TOTP.step + 1) })
    end

    def test_a_passkey_confirms
        call(:post, "/session/confirm/challenge")
        assertion = @client.get(challenge: reply.dig("data", "challenge"),
                                user_verified: true)
        assert_equal 200, call(:post, "/confirm", { credential: assertion })
    end

    def test_a_password_changes
        assert_equal 200, call(:put, "/session/password",
                               { current: PASSWORD, password: NEW })
    end

    private

    # The store, taken once at a time: entered again while held, an
    # error, as a lock that is not reentrant would be.
    def locked
        held = false
        lambda do |&block|
            raise "the store entered while held" if held && @strict
            held = true
            begin
                block.call(@store)
            ensure
                held = false
            end
        end
    end

    # alice signed in by password and her app, with a passkey.
    def prepared
        @secret = TOTP.generate
        Sesam::Totps.new(@store).enrol("alice", TOTP.seal("alice", @secret))
        users.password!("alice", PASSWORD)
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        call(:post, "/session/second",
             { pending: reply.dig("data", "pending"),
               totp: TOTP.code(@secret, TOTP.step) })
        registered
    end

    def registered
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = @client.create(challenge: reply.dig("data", "challenge"),
                              user_verified: true)
        call(:post, "/passkeys", { credential: made, label: "phone" })
    end
end
