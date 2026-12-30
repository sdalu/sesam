# frozen_string_literal: true

module Sesam
    class Proofs
        # A passkey: a way in where sign_in names it, confirming a
        # change wherever a list does, as a password does (its user
        # verified); a second proof after a password where second
        # names it (the device enough).
        class Passkey < Proof
            KIND = "passkey"
            ROLES = %i[first second confirm].freeze

            # A passkey named wants the Passkey that checks it.
            def wants(settings)
                "passkey, and no passkey given" unless
                    settings.passkey
            end

            # An assertion, from its ceremony's second call: the
            # authenticator's answer, under one name in every role.
            def field(_role) = "credential"

            # To confirm, a passkey recorded as verifying its user (one
            # registered discoverable, its user verified then): a
            # security key proves possession alone, which a second
            # proof asks and a confirmation does not take.
            def usable?(user, store, role, _settings)
                keys = Passkeys.new(store).of(user)
                role == :confirm ? keys.any?(&:discoverable) : keys.any?
            end

            def prover = :PasskeyRoutes

            # The ceremony of its assertion at an invitation's spend
            # (Web::InviteKey).
            INVITATION = "invite_key"

            def way_in? = true

            def holds?(user, body, role, context)
                proved if prover_in(context).holds?(user, body[field(role)],
                                                    role.to_s)
            end

            # The assertion verified before the change's transaction
            # against the record and challenge as read; the ceremony and
            # the counter spent in it, refused where either moved.
            def checked(user, body, role, context)
                prover_in(context).checked(user, body[field(role)], role.to_s)
            end

            def spent!(checked, _store, context)
                proved if prover_in(context).spent_held!(checked)
            end

            # A refused answer's ceremony, spent alone: its cookie,
            # saved, cannot try again.
            def refused(user, role, context)
                prover_in(context).refused_spent!(user, role.to_s)
            end

            # Refused at a confirmation, a way in's own refusal
            # (passkey_refused), as a password's there is; at a second
            # step, a second proof's. Counted as any proof's (Proof#bound).
            def bound(role)
                return super unless role == :confirm
                super.with(refusal: :passkey_refused)
            end

            # A recovery link where a second step asks one: a passkey
            # signs in alone, and the mailbox must not pass over the
            # one held, a security key included (a link adds none
            # beside it: Web::InvitedPasskey#passkey_unheld!).
            def guards_invitation?(invite, settings)
                invite.recovery && settings.second.include?(KIND)
            end

            # At an invitation's spend, an assertion with a field and a
            # challenge of its own (`key`, the ceremony INVITATION),
            # apart from the passkey a spend registers (`credential`);
            # possession enough, as at a second step.
            def invitation_field = "key"

            def holds_invitation?(user, body, context)
                proved if prover_in(context).holds?(user,
                                                    body[invitation_field],
                                                    INVITATION)
            end

            def refused_invitation(user, context)
                prover_in(context).refused_spent!(user, INVITATION)
            end

            # The passkeys a user had, dropped by a reset where the
            # issuer's policy says (Settings#drops?).
            def reset(invite, store, settings)
                return unless settings.drops?(:passkeys, invite)
                Passkeys.new(store, guarded: true).clear(invite.user)
            end
        end
    end
end
