# frozen_string_literal: true

module Sesam
    class Settings
        # What a spent invitation does to the account it resets, said by
        # who issued it (Invite#recovery): an administrator
        # (`invitation`, Users#invite, wanted wherever sign_in names a
        # way in) or the user's mailbox (`recovery`, a link asked for
        # from the sign-in screen, off where not given). Each a Hash of
        # Symbols naming every field the configuration can answer and
        # no other (Checks' rule): no field has a default, a setting
        # with nothing to do is refused, and a field missing is refused
        # where it would answer.
        module Policies
            # The values a field takes; `lasts`, the seconds a link
            # lasts, a whole number more than 0.
            VALUES = { sessions: %i[end keep], keys: %i[keep drop],
                       passkeys: %i[keep drop], totp: %i[keep drop],
                       password_on_passkey: %i[keep drop] }.freeze

            # The fields that are each a kind a user may hold, kept
            # apart from the rest of the settings: a kind not declared
            # (unanswered) is dropped by an administrator's invitation,
            # so that what was held does not come back with the kind.
            HELD = %i[keys passkeys totp].freeze

            # Each issuer's fields. A recovery link has no `totp`: the
            # mailbox alone never takes off a second factor.
            FIELDS = { invitation: %i[sessions keys passkeys totp
                                      password_on_passkey],
                       recovery: %i[lasts sessions keys passkeys
                                    password_on_passkey] }.freeze

            # The policy of whoever issued `invite` (an Invite), a frozen
            # Hash; Error where it has none (#policy?).
            def policy(invite)
                issuer = invite.recovery ? :recovery : :invitation
                public_send(issuer) or
                    raise Error, "#{issuer}: none, and an invitation of " \
                                 "#{invite.user} is under it"
            end

            # Whether whoever issued `link` (an Invite) has a policy now:
            # a recovery link has none where recovery is off, nor an
            # administrator's invitation where sign_in is empty. An
            # invitation without one opens nothing (Web::InviteRoutes).
            def policy?(link) = !(link.recovery ? recovery : invitation).nil?

            # Whether spending `invite` drops what `field` is about: as
            # its issuer's policy says, and, for an administrator's,
            # whatever is held of a kind not declared (HELD).
            def drops?(field, invite)
                policy = policy(invite)
                return policy[field] == :drop if policy.key?(field)
                !invite.recovery && HELD.include?(field) &&
                    !unanswered(:invitation, field).nil?
            end

            # Whether spending `invite` ends its user's other sessions.
            def ends_sessions?(invite) = policy(invite)[:sessions] == :end

            private

            # A link checked first: what it wants (a session, a sign-in,
            # an administrator's invitation) is said under its name.
            def policies!(set)
                @recovery = policy_of(set, :recovery)
                @invitation = policy_of(set, :invitation)
                return if @invitation || @sign_in.empty?
                raise Error, "invitation: wanted, sign_in naming a way " \
                             "in (Users#invite)"
            end

            # set[issuer], a frozen copy checked whole; nil where not
            # given.
            def policy_of(set, issuer)
                given = set[issuer]
                return nil if given.nil?
                unless given.is_a?(Hash)
                    raise Error, "#{issuer}: a Hash, not #{given.inspect}"
                end
                issuer_held!(issuer, set)
                fields!(issuer, given)
                given.to_h do |field, value|
                    [field, value!(issuer, field, value)]
                end.freeze
            end

            # What each issuer's link or invitation stands on.
            def issuer_held!(issuer, set)
                said = if issuer == :invitation
                           "sign_in is empty" if @sign_in.empty?
                       else
                           recovery_held(set)
                       end
                raise Error, "#{issuer}: given, and #{said}" if said
            end

            # A link ends in a sign-in to a session, and an
            # administrator's invitation stays the way back.
            def recovery_held(set)
                return "there is no session" unless @session
                return "sign_in is empty" if @sign_in.empty?
                "no invitation (an administrator's)" if set[:invitation].nil?
            end

            # Every field answering given, none other.
            def fields!(issuer, given)
                unknown = given.keys - FIELDS[issuer]
                field!(issuer, unknown, "not a field") unless unknown.empty?
                FIELDS[issuer].each do |field|
                    stray = unanswered(issuer, field)
                    if stray && given.key?(field)
                        field!(issuer, [field], "given, and #{stray}")
                    elsif !stray && !given.key?(field)
                        field!(issuer, [field], "missing")
                    end
                end
            end

            def field!(issuer, fields, said)
                named = fields.map { it.is_a?(Symbol) ? it.to_s : it.inspect }
                raise Error, "#{issuer}: #{named.join(", ")}: #{said}"
            end

            # Why `field` answers nothing here; nil where it does.
            def unanswered(issuer, field)
                case field
                when :keys then "api_keys is false" unless @api_keys
                when :passkeys then passkeys_unanswered(issuer)
                when :totp then "no list names totp" unless totp?
                when :password_on_passkey then both_unanswered
                end
            end

            # An invitation spent on a passkey leaves the password where
            # a user may hold both.
            def both_unanswered
                return if (%w[password passkey] - @sign_in).empty?
                "sign_in names not both password and passkey"
            end

            # A passkey asked second is a second factor, which the
            # mailbox must not drop.
            def passkeys_unanswered(issuer)
                return "no passkey given" unless @passkey
                return unless issuer == :recovery
                "second names passkey" if @second.include?("passkey")
            end

            def totp? = @confirms.include?("totp")

            def value!(issuer, field, value)
                if field == :lasts
                    return value if value.is_a?(Integer) && value.positive?
                    field!(issuer, [field], "seconds, a whole number more " \
                                            "than 0, not #{value.inspect}")
                end
                return value if VALUES[field].include?(value)
                field!(issuer, [field], "one of #{VALUES[field].join(", ")}, " \
                                        "not #{value.inspect}")
            end
        end
    end
end
