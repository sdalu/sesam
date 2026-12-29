# frozen_string_literal: true

module Sesam
    class Settings
        # Each limit a route counts against over the throttle's window
        # (recover_by_try_day and recover_by_name_day over
        # recovery_daily's), as it is unless given
        # (`limits:`): failed sign-ins by name and address and by
        # address, refused passkey sign-ins and challenges issued by
        # address, failed second proofs by name and address and by name
        # alone, wrong proofs at a confirmation by the credential that
        # asks, failed invitation lookups by address, a mailed code's
        # guesses and the codes sent a name, links asked by address,
        # those mailed a name for one address asking, a window and a day,
        # and for all of them a day.
        LIMITS = { sign_in_by_try: 5, sign_in_by_peer: 20,
                   passkey_by_peer: 20, challenges_by_peer: 60,
                   second_by_try: 5, second_by_name: 5,
                   confirm_by_credential: 5, lookups_by_peer: 20,
                   code_guesses: 5, codes_sent: 3, recover_by_peer: 20,
                   recover_by_try: 3, recover_by_try_day: 10,
                   recover_by_name_day: 30 }.freeze

        # The limits a Settings holds, one by name (LIMITS' keys).
        Limits = Data.define(*LIMITS.keys)

        # How the limits given are checked (Checks' rule: refused when
        # the Settings is made).
        module LimitChecks
            private

            # LIMITS, with what `given` (a Hash over its keys) says
            # instead: each a whole number more than 0, since none would
            # refuse every try and a fraction no count reaches.
            def limits_of(given)
                limits_known!(given)
                limits = LIMITS.merge(given).to_h do |key, count|
                    counted!(key, count)
                end
                Limits.new(**limits)
            end

            def limits_known!(given)
                unless given.is_a?(Hash)
                    raise Error, "limits: a Hash, not #{given.class}"
                end
                unknown = given.keys - LIMITS.keys
                return if unknown.empty?
                raise Error, "limits: not a limit: #{unknown.join(", ")}"
            end

            def counted!(key, count)
                return [key, count] if count.is_a?(Integer) && count.positive?
                raise Error, "limits: #{key}: a whole number more than 0"
            end
        end
    end
end
