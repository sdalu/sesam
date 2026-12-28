# frozen_string_literal: true

require "test_helper"
require "sesam/passkey"
require "settings_laid"

# What an application tells sesam of its passkey, refused when no gate
# could work with it.
class SettingsPasskeyTest < Minitest::Test
    include SettingsLaid

    SESSION = Sesam::Session.new("s" * 40, lifetime: 60, marked_for: 60)
    PASSKEY = Sesam::Passkey.new("https://app.example.org")

    # What second: refuses, given a session and a fresh_for, with the
    # whole message of each.
    SECOND_REFUSED = {
        { second: %w[sms], session: SESSION } =>
            "second: among passkey, totp, code, not sms",
        { second: %w[passkey], session: SESSION } =>
            "second: passkey, and no passkey given",
        { second: %w[passkey], passkey: PASSKEY } =>
            "sign_in: a proof ends in a session, and there is no session"
    }.freeze

    # A passkey ends in a session: none to give, no passkey; passkeys
    # named in no list, none either, and one given is refused.
    def test_a_passkey_wants_a_session_and_to_be_named
        passkey = Sesam::Passkey.new("https://app.example.org")
        assert_raises(Sesam::Settings::Error) { settings(passkey:) }
        session = Sesam::Session.new("s" * 40, lifetime: 60, marked_for: 60)
        assert_same passkey,
                    settings(passkey:, session:, fresh_for: 60,
                             sign_in: %w[passkey]).passkey
        assert_raises(Sesam::Settings::Error) do
            settings(passkey:, session:, fresh_for: 60, sign_in: %w[password])
        end
    end

    # Only nil is no passkey: false is not a Passkey, and is refused as
    # a totp: false is.
    def test_a_passkey_false_is_refused
        session = Sesam::Session.new("s" * 40, lifetime: 60, marked_for: 60)
        error = assert_raises(Sesam::Settings::Error) do
            settings(passkey: false, session:, fresh_for: 60,
                     sign_in: %w[passkey])
        end
        assert_includes error.message, "a Sesam::Passkey, not a FalseClass"
    end

    # A passkey kept as a proof alone is kept, and wants one given; a
    # kind no list may name, or one without a session, is refused.
    def test_second_proofs_are_checked
        kept = settings(passkey: PASSKEY, session: SESSION, fresh_for: 60,
                        sign_in: %w[password], second: %w[passkey])
        assert_same PASSKEY, kept.passkey
        SECOND_REFUSED.each do |given, said|
            error = assert_raises(Sesam::Settings::Error) do
                settings(sign_in: %w[password], fresh_for: 60, **given)
            end
            assert_equal said, error.message
        end
    end
end
