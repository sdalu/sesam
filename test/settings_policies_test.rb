# frozen_string_literal: true

require "policies_given"

# What a spent invitation does, said by who issued it (Settings::
# Policies): `invitation`, an administrator's; `recovery`, a link's,
# off unless given. Each a Hash naming every field the configuration
# answers, its values Symbols; anything else refused, the error
# naming the issuer and the field.
class SettingsPoliciesTest < Minitest::Test
    include PoliciesGiven

    def test_each_policy_is_held_as_given
        made = settings(**ALL, invitation: INVITATION, recovery: RECOVERY)
        assert_equal INVITATION, made.invitation
        assert_equal RECOVERY, made.recovery
        assert made.invitation.frozen? && made.recovery.frozen?
    end

    def test_recovery_is_off_unless_given
        assert_nil settings(**ALL, invitation: INVITATION).recovery
    end

    def test_the_old_settings_are_none
        %i[reset_passkeys reset_keys reset_sessions reset_totp
           reset_password recovery_for].each do |gone|
            refused("not a setting: #{gone}",
                    **ALL, invitation: INVITATION, gone => "keep")
        end
    end

    def test_a_policy_is_a_hash
        [true, "drop", [%i[sessions end]]].each do |bad|
            refused("recovery: a Hash, not #{bad.inspect}",
                    **ALL, invitation: INVITATION, recovery: bad)
            refused("invitation: a Hash, not #{bad.inspect}",
                    **ALL, invitation: bad)
        end
    end

    def test_an_unknown_field_is_refused
        refused("invitation: wipe: not a field",
                **ALL, invitation: INVITATION.merge(wipe: :drop))
        refused("invitation: lasts: not a field",
                **ALL, invitation: INVITATION.merge(lasts: 60))
    end

    # A key no Symbol is no field, said by the error, not a NoMethodError.
    def test_a_key_that_is_no_symbol_is_refused
        [false, nil].each do |key|
            refused("invitation: #{key.inspect}: not a field",
                    **ALL, invitation: INVITATION.merge(key => :keep))
        end
    end

    # A recovery link never drops a second factor: it has no totp.
    def test_recovery_has_no_totp
        refused("recovery: totp: not a field",
                **ALL, invitation: INVITATION,
                       recovery: RECOVERY.merge(totp: :keep))
    end

    def test_each_field_answering_is_wanted
        INVITATION.each_key do |field|
            refused("invitation: #{field}: missing",
                    **ALL, invitation: INVITATION.except(field))
        end
        RECOVERY.each_key do |field|
            refused("recovery: #{field}: missing",
                    **ALL, invitation: INVITATION,
                           recovery: RECOVERY.except(field))
        end
    end

    def test_a_value_is_one_of_its_symbols
        { sessions: "end", keys: :lose, passkeys: "drop",
          totp: :wipe, password_on_passkey: nil }.each do |field, bad|
            allowed = field == :sessions ? "end, keep" : "keep, drop"
            refused("invitation: #{field}: one of #{allowed}, not " \
                    "#{bad.inspect}",
                    **ALL, invitation: INVITATION.merge(field => bad))
        end
    end

    def test_lasts_is_whole_seconds_more_than_zero
        [0, -1, 1.5, "3600", nil].each do |bad|
            refused("recovery: lasts: seconds, a whole number from 1 to " \
                    "#{Sesam::Tokens::LONGEST}, not #{bad.inspect}",
                    **ALL, invitation: INVITATION,
                           recovery: RECOVERY.merge(lasts: bad))
        end
    end

    # An open link blocks every new ask for its life: no longer than a
    # token lasts.
    def test_lasts_is_bounded_by_the_longest_a_token_lasts
        longest = Sesam::Tokens::LONGEST
        settings(**ALL, invitation: INVITATION,
                        recovery: RECOVERY.merge(lasts: longest))
        [longest + 1, 10**12].each do |bad|
            refused("recovery: lasts: seconds, a whole number from 1 to " \
                    "#{longest}, not #{bad}",
                    **ALL, invitation: INVITATION,
                           recovery: RECOVERY.merge(lasts: bad))
        end
    end
end
