# frozen_string_literal: true

require "test_helper"
require "sesam/passkey"

# Settings where every policy field answers (ALL: keys, passwords and
# passkeys signing in, an app asked second), each issuer's policy whole
# (INVITATION, RECOVERY), and a refusal's whole message.
module PoliciesGiven
    STORE = ->(&block) { block.call(TestStore.fresh) }
    SESSION = Sesam::Session.new("s" * 40, lifetime: 3600)
    PASSKEY = Sesam::Passkey.new("https://app.example.org")
    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")

    ALL = { api_keys: true, proxies: [], session: SESSION, fresh_for: 600,
            passkey: PASSKEY, sign_in: %w[password passkey], second: %w[totp],
            totp: TOTP }.freeze

    INVITATION = { sessions: :end, keys: :drop, passkeys: :drop,
                   totp: :drop, password_on_passkey: :drop }.freeze

    RECOVERY = { lasts: 3600, sessions: :end, keys: :drop,
                 passkeys: :keep, password_on_passkey: :keep }.freeze

    def settings(**) = Sesam::Settings.new(store: STORE, **)

    def refused(said, **)
        error = assert_raises(Sesam::Settings::Error) { settings(**) }
        assert_equal said, error.message
    end
end
