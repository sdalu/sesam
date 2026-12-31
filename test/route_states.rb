# frozen_string_literal: true

require "totp_held"

# Each of sesam's routes that writes, or reads, for a user, and what it
# is asked past, alice's; the application taking every kind of proof.
module RouteStates
    include TotpHeld

    NEW = "another long password"

    CONFIRMED = -> { { current: PASSWORD } }

    # Each route: whom it acts for, what it is asked past (a method
    # below), its verb, path and body.
    ROUTES = [
        [:caller, :signed, :get, "/session"],
        [:caller, :signed, :put, "/session/password",
         -> { { current: PASSWORD, password: NEW } }],
        [:caller, :signed, :delete, "/sessions", CONFIRMED],
        [:caller, :signed, :get, "/passkeys"],
        [:caller, :signed, :post, "/passkeys/challenge", CONFIRMED],
        [:caller, :registering, :post, "/passkeys",
         -> { { credential: @made } }],
        [:caller, :keyed_in, :delete, "/passkeys/:id", CONFIRMED],
        [:caller, :keyed_in, :post, "/session/confirm/challenge"],
        [:caller, :signed, :post, "/session/confirm/code"],
        [:caller, :holding_app, :get, "/totp"],
        [:caller, :signed, :post, "/totp/secret", CONFIRMED],
        [:caller, :enrolling, :post, "/totp",
         -> { { pending: @pending, totp: code } }],
        [:caller, :holding_app, :delete, "/totp", -> { { totp: code } }],
        [:caller, :signed, :get, "/keys"],
        [:caller, :signed, :post, "/keys", CONFIRMED],
        [:caller, :holding_key, :delete, "/keys/:id", CONFIRMED],
        [:invitation, :invited, :post, "/session/invite/check",
         -> { { token: @link } }],
        [:invitation, :invited, :post, "/session/invite",
         -> { { token: @link, password: NEW } }],
        [:invitation, :invited, :post, "/session/invite/challenge",
         -> { { token: @link } }],
        [:invitation, :invited_key, :post, "/session/invite/passkey",
         -> { { token: @link, credential: @made } }],
        [:invitation, :recovering, :post, "/session/invite/key/challenge",
         -> { { token: @link } }],
        [:password, :known, :post, "/session/password",
         -> { { name: "alice", password: PASSWORD } }],
        [:pending, :waiting, :post, "/session/second/challenge",
         -> { { pending: @pending } }],
        [:pending, :waiting, :post, "/session/second/code",
         -> { { pending: @pending } }],
        [:pending, :waiting, :post, "/session/second",
         -> { { pending: @pending, totp: code } }]
    ].freeze

    def setup
        super
        @given = { recovery: {}, second: %w[totp passkey code], totp: TOTP,
                   own_keys: true }
        @client = WebAuthn::FakeClient.new(ORIGIN)
        @asked = []
        app.set :test_settings, settings(**@given)
        hooked(-> { @asked })
    end

    private

    def holding_key
        signed
        @id = @store.first(:user_keys, user: "alice")[:id]
    end

    def known = users.password!("alice", PASSWORD)

    # Signed in, holding an app, or none.
    def holding_app = signed_in_as_alice

    def signed
        Sesam::Totps.new(@store).remove("alice")
        signed_in_as_alice
    end

    # A registration begun, its answer made; then kept (@id).
    def registering
        signed
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        @made = created(@client)
    end

    def keyed_in
        registering
        call(:post, "/passkeys", { credential: @made })
        @id = reply.dig("data", "id")
    end

    def enrolling
        signed
        call(:post, "/totp/secret", { current: PASSWORD })
        @secret, @pending = reply["data"].values_at("secret", "pending")
    end

    def invited = @link = users.invite("alice")

    def invited_key
        invited
        call(:post, "/session/invite/challenge", { token: @link })
        @made = created(@client)
    end

    # A recovery link, alice holding a passkey it asks.
    def recovering
        keyed_in
        @link = users.invite("alice", seconds: 60, recovery: true)
    end

    # Signed in by password, waiting for her second proof.
    def waiting
        keyed_in
        clear_cookies
        Sesam::Totps.new(@store).enrol("alice", TOTP.seal("alice", @secret))
        @asked = %w[totp passkey code]
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        @pending = reply.dig("data", "pending")
    end

    # A code always sent, and the second proofs `asked` says asked.
    def hooked(asked)
        return if hooks.method_defined?(:send_code, false)
        hooks.define_method(:send_code) { |*| true }
        hooks.define_method(:second_by) { |*| asked.call }
    end
end
