# frozen_string_literal: true

module Sesam
    class Proofs
        # A password: a way in, and what confirms a change where its
        # user has one. A wrong one is a sign-in's failure.
        class Password < Proof
            KIND = "password"
            ROLES = %i[first confirm].freeze

            def field(role) = role == :confirm ? "current" : nil

            def usable?(user, store, _role, settings)
                settings.password?(user, Users.new(store))
            end

            def prover = :SessionRoutes

            def off = :password_off

            def way_in? = true

            # Asked instead of an app at a confirmation (Totp#gives_way?):
            # the preference is the password's, not every way in's.
            def preferred? = true

            # A password guessed must not be enough: what a user set up
            # besides is asked after it.
            def asks_second? = true

            def holds?(user, body, role, context)
                proved if prover_in(context).holds?(user, body[field(role)])
            end

            # The scrypt run before the change's transaction; nothing to
            # spend in it.
            def checked(user, body, role, context)
                proved if prover_in(context).holds?(user, body[field(role)])
            end

            def spent!(checked, _store, _context) = checked

            # The password a user had, dropped by a reset where the
            # issuer's policy says (Settings#drops?,
            # password_on_passkey): what an invitation spent on a
            # passkey leaves it; one spent on a password sets the new
            # one, the resets running first. Dropped as well, by an
            # administrator's invitation, where sign_in no longer names
            # password: a kind not declared stays dropped, as the
            # others are (Settings#drops?).
            def reset(invite, store, settings)
                return unless settings.drops?(:password_on_passkey, invite) ||
                              undeclared?(invite, settings)
                Users.new(store, guarded: true).unpassword!(invite.user)
            end

            # A password kept by no way in: sign_in does not name it, or
            # they are asked elsewhere (Settings#passwords_asked?).
            def undeclared?(invite, settings)
                !invite.recovery && (settings.passwords_asked? ||
                                     !settings.sign_in.include?(KIND))
            end

            # A right one forgets the password's confirmations by the
            # credential and the sign-in's failures, never a second
            # proof's: whoever guessed the password must still meet the
            # second step's lockout.
            def bound(_role)
                Bound.new(kind:, keys: :sign_in, limit: :credential,
                          forgets: %i[credential sign_in],
                          refusal: :current_password_refused)
            end
        end
    end
end
