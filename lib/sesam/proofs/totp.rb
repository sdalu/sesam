# frozen_string_literal: true

module Sesam
    class Proofs
        # An authenticator app's code (RFC 6238): a second proof, or
        # one confirming a change.
        class Totp < Proof
            KIND = "totp"
            ROLES = %i[second confirm].freeze

            # An app named wants the Sesam::Totp that checks its codes.
            def wants(settings)
                "totp, and no totp given (a Sesam::Totp)" unless
                    settings.totp.is_a?(Sesam::Totp)
            end

            def field(_role) = "totp"

            def usable?(user, store, _role, _settings)
                !Totps.new(store).of(user).nil?
            end

            def prover = :TotpRoutes

            # An enrolment's secret, waiting for its first code.
            def purposes = [["totp", 600, :ways]]

            def off = :totp_off

            # A password, which a guesser may hold, is asked instead where
            # it can be (Password#preferred?): an app is what it must not
            # pass over.
            def gives_way? = true

            # An app's removal asks the app alone: the password must not
            # take off the second proof (a lost device is an
            # administrator's invitation).
            def confirms_alone?(change) = change == :totp_removed

            def holds?(user, body, role, context)
                proved if prover_in(context).holds?(user, body[field(role)])
            end

            # The code checked before the change's transaction, which
            # it costs nothing to: a wrong one refused before the
            # change's making (Web::Confirm#changed!'s prepare:). Its
            # step is spent by #spent!, inside it.
            def checked(user, body, role, context)
                prover_in(context).step_held(user, body[field(role)])
            end

            def spent!(checked, _store, context)
                proved if prover_in(context).step_spent!(checked)
            end

            # An enrolment the reset keeps guards the invitation: a
            # mailbox alone would otherwise pass over it.
            def guards_invitation?(invite, settings)
                !settings.drops?(:totp, invite)
            end

            # The enrolment, kept apart from the ways in, dropped by a
            # reset where the issuer's policy says (Settings#drops?: a
            # recovery link's never does).
            def reset(invite, store, settings)
                return unless settings.drops?(:totp, invite)
                Totps.new(store, guarded: true).remove(invite.user)
            end
        end
    end
end
