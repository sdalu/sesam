# frozen_string_literal: true

module Sesam
    class Proofs
        # A passkey: a way in where accepted, and, offered as a proof,
        # a second one after a password or one confirming a change.
        class Passkey < Proof
            KIND = "passkey"
            ROLES = %i[first second confirm].freeze

            # A passkey offered wants the Passkey that checks it.
            def wants(settings)
                "proofs: passkey, and no passkey given" unless
                    settings.passkey
            end
        end
    end
end
