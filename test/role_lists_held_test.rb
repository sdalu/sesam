# frozen_string_literal: true

require "role_lists"

# What the role lists say together and of what else is given, refused
# when made (Settings::Error naming the setting): a kind no one could
# be asked, a list asking what nothing checks, settings admitting
# nobody.
class RoleListsHeldTest < Minitest::Test
    include RoleLists

    def test_confirm_only_names_nothing_another_list_names
        refused(:confirm_only, confirm_only: %w[totp], second: %w[totp],
                               totp: TOTP)
        refused(:confirm_only, confirm_only: %w[passkey], passkey: PASSKEY,
                               sign_in: %w[passkey])
    end

    def test_a_list_named_wants_a_session
        refused(:sign_in, session: nil)
        refused(:second, session: nil, sign_in: [], second: %w[code],
                         api_keys: true)
        refused(:confirm_only, session: nil, sign_in: [],
                               confirm_only: %w[code], api_keys: true)
    end

    def test_what_is_asked_of_a_user_wants_a_sign_in
        refused(:second, sign_in: [], second: %w[code], api_keys: true)
        refused(:confirm_only, sign_in: [], confirm_only: %w[code],
                               api_keys: true)
    end

    # SecondRoutes never asks the first kind again, and a passkey
    # asked second is asked after a password.
    def test_passkey_alone_after_passkey_alone_is_refused
        refused(:second, sign_in: %w[passkey], second: %w[passkey],
                         passkey: PASSKEY)
        refused(:second, sign_in: %w[passkey], second: %w[passkey totp],
                         passkey: PASSKEY, totp: TOTP)
        assert settings(sign_in: %w[password passkey],
                        second: %w[passkey totp], passkey: PASSKEY,
                        totp: TOTP)
    end

    def test_nobody_admitted_is_refused
        error = refused(:sign_in, sign_in: [])
        assert_match(/nobody/, error.message)
        assert settings(sign_in: [], api_keys: true)
        assert settings(sign_in: [], lan: ["192.0.2.0/24"], proxies: [])
    end

    def test_a_passkey_is_named_where_given_and_given_where_named
        refused(:passkey, passkey: PASSKEY)
        refused(:sign_in, sign_in: %w[passkey])
        refused(:second, second: %w[passkey])
        refused(:confirm_only, confirm_only: %w[passkey])
        named = settings(confirm_only: %w[passkey], passkey: PASSKEY)
        assert_same PASSKEY, named.passkey
    end

    def test_a_totp_is_named_where_given_and_given_where_named
        refused(:totp, totp: TOTP)
        refused(:second, second: %w[totp])
        refused(:confirm_only, confirm_only: %w[totp])
        assert_same TOTP, settings(confirm_only: %w[totp], totp: TOTP).totp
    end

    # A mailed code's guesses are counted while it lives, wherever it
    # is named.
    def test_a_code_named_wants_a_throttle_outlasting_it
        short = Sesam::Throttle.new(window: 599)
        refused(:throttle, second: %w[code], throttle: short)
        refused(:throttle, confirm_only: %w[code], throttle: short)
    end

    def test_a_recovery_link_wants_a_sign_in
        refused(:recovery, recovery: { lasts: 60, sessions: :end },
                           sign_in: [], api_keys: true)
    end
end
