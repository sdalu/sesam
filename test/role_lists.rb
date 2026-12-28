# frozen_string_literal: true

require "test_helper"
require "sesam/passkey"

# Settings with a session and passwords signing in, given what a test
# says of the role lists, and a refusal naming its setting.
module RoleLists
    STORE = ->(&block) { block.call(TestStore.fresh) }
    SESSION = Sesam::Session.new("s" * 40, lifetime: 3600)
    PASSKEY = Sesam::Passkey.new("https://app.example.org")
    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")

    def settings(**)
        Sesam::Settings.new(store: STORE, session: SESSION,
                            sign_in: %w[password], **)
    end

    def refused(setting, **)
        error = assert_raises(Sesam::Settings::Error, setting.to_s) do
            settings(**)
        end
        assert_match(/\A#{setting}: /, error.message)
        error
    end
end
