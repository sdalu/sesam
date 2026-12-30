# frozen_string_literal: true

# The policies the suite's tests spend invitations under unless they
# say (Sesam::Settings::Policies), each cut to the fields the settings
# answer: an administrator's invitation drops the app and the password,
# a recovery link keeps them, both keep the passkeys and drop the API
# keys and the other sessions; a link lasts an hour.
module SuitePolicies
    POLICIES = {
        invitation: { sessions: :end, keys: :drop, passkeys: :keep,
                      totp: :drop, password_on_passkey: :drop },
        recovery: { lasts: 3600, sessions: :end, keys: :drop,
                    passkeys: :keep, password_on_passkey: :keep }
    }.freeze

    module_function

    # `given` with an administrator's invitation under POLICIES where
    # sign_in names a way in, recovery off: a Hash given for either is
    # laid over POLICIES (`recovery: {}` turns recovery on), anything
    # else passed as given.
    def laid(given)
        given = given.dup
        given[:invitation] = {} if invited?(given)
        POLICIES.each_key do |issuer|
            laid = given[issuer]
            next unless laid.is_a?(Hash)
            given[issuer] = policy_in(issuer, given).merge(laid)
        end
        given
    end

    # Whether `given` wants an invitation's policy it does not say.
    def invited?(given)
        sign_in = given[:sign_in]
        return false if given.key?(:invitation) || !sign_in.is_a?(Array)
        (sign_in - (asked?(given) ? %w[password] : [])).any?
    end

    # POLICIES[issuer], the fields `given` answers.
    def policy_in(issuer, given)
        POLICIES[issuer].reject { |field, _| unanswered?(issuer, field, given) }
    end

    def unanswered?(issuer, field, given)
        case field
        when :keys then !given[:api_keys]
        when :passkeys then !given[:passkey] || second_passkey?(issuer, given)
        when :totp then !named(given).include?("totp")
        when :password_on_passkey
            asked?(given) ||
                !(%w[password passkey] - Array(given[:sign_in])).empty?
        end
    end

    def asked?(given) = given[:passwords] == :asked

    def named(given)
        %i[sign_in second confirm_only].flat_map { Array(given[it]) }
    end

    def second_passkey?(issuer, given)
        issuer == :recovery && Array(given[:second]).include?("passkey")
    end
end
