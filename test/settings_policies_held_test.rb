# frozen_string_literal: true

require "policies_given"

# Where each policy and each field stands (Settings::Policies): a field
# is given exactly where the configuration answers it, an
# administrator's invitation wherever sign_in names a way in and only
# there, a recovery link only with a session, a sign-in and an
# administrator's invitation to fall back on.
class SettingsPoliciesHeldTest < Minitest::Test
    include PoliciesGiven

    def test_an_invitation_is_wanted_where_sign_in_names_a_way_in
        refused("invitation: wanted, sign_in naming a way in " \
                "(Users#invite)", **ALL)
    end

    def test_an_invitation_where_nothing_signs_in_is_refused
        refused("invitation: given, and sign_in is empty",
                api_keys: true, invitation: { sessions: :end })
    end

    def test_keys_only_where_api_keys
        refused("invitation: keys: given, and api_keys is false",
                **ALL, api_keys: false, invitation: INVITATION)
        refused("recovery: keys: given, and api_keys is false",
                **ALL, api_keys: false, invitation: INVITATION.except(:keys),
                       recovery: RECOVERY)
    end

    def test_passkeys_only_where_a_passkey_is_given
        bare = { **ALL, sign_in: %w[password], passkey: nil }
        refused("invitation: passkeys: given, and no passkey given",
                **bare, invitation: INVITATION.except(:password_on_passkey))
    end

    # A passkey asked second is a second factor, which the mailbox must
    # not drop.
    def test_a_link_never_says_of_a_second_passkey
        given = { **ALL, sign_in: %w[password], second: %w[passkey],
                         totp: nil }
        policies = { invitation: INVITATION.except(:totp,
                                                   :password_on_passkey) }
        recovery = RECOVERY.except(:password_on_passkey)
        refused("recovery: passkeys: given, and second names passkey",
                **given, **policies, recovery:)
        made = settings(**given, **policies,
                        recovery: recovery.except(:passkeys))
        refute made.recovery.key?(:passkeys)
    end

    def test_totp_only_where_a_list_names_it
        refused("invitation: totp: given, and no list names totp",
                **ALL, second: [], totp: nil, invitation: INVITATION)
    end

    def test_password_on_passkey_only_where_both_sign_in
        refused("invitation: password_on_passkey: given, and sign_in " \
                "names not both password and passkey",
                **ALL, sign_in: %w[password], passkey: nil,
                       invitation: INVITATION.except(:passkeys))
    end

    def test_a_link_wants_a_session
        refused("recovery: given, and there is no session",
                api_keys: true, recovery: { lasts: 60, sessions: :end })
    end

    def test_a_link_wants_a_sign_in
        refused("recovery: given, and sign_in is empty",
                api_keys: true, session: SESSION, fresh_for: 600,
                proxies: [], recovery: { lasts: 60, sessions: :end })
    end

    # Where a link cannot reach, an administrator's invitation is the
    # way back.
    def test_a_link_wants_an_administrator_s_invitation
        refused("recovery: given, and no invitation (an administrator's)",
                **ALL, recovery: RECOVERY)
    end

    # A passkey asked second is asked only after a password.
    def test_a_second_passkey_wants_a_password
        refused("second: passkey, asked only after a password, and " \
                "sign_in names no password",
                session: SESSION, fresh_for: 600, passkey: PASSKEY,
                proxies: [], sign_in: %w[passkey],
                second: %w[passkey totp], totp: TOTP)
    end
end
