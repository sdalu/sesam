# frozen_string_literal: true

module Sesam
    class Proofs
        # A passkey: a way in where accepted, and, offered as a proof,
        # a second one after a password (the device enough) or one
        # confirming a change (its user verified).
        class Passkey < Proof
            KIND = "passkey"
            ROLES = %i[first second confirm].freeze

            # A passkey offered wants the Passkey that checks it.
            def wants(settings)
                "proofs: passkey, and no passkey given" unless
                    settings.passkey
            end

            # An assertion, from its ceremony's second call: a second
            # proof's the authenticator's answer, a confirmation's
            # beside its other fields.
            def field(role) = role == :second ? "credential" : "passkey"

            def usable?(user, store) = Passkeys.new(store).of(user).any?

            def holds?(user, body, role, context)
                proved if context.passkey_holds?(user, body[field(role)], role)
            end

            # The passkeys a user had, dropped by a reset unless kept
            # (Settings#reset_passkeys).
            def reset(user, store, settings)
                return if settings.reset_passkeys == "keep"
                Passkeys.new(store).clear(user)
            end
        end
    end
end
