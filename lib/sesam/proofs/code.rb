# frozen_string_literal: true

module Sesam
    class Proofs
        # A code mailed by the application: a second proof, or one
        # confirming a change; asked only where the application says,
        # since only it can send one.
        class Code < Proof
            KIND = "code"
            ROLES = %i[second confirm].freeze

            def field(_role) = "code"

            # The token the code was sent with (`sent`).
            def extras(_role) = ["sent"]

            def default?(_role) = false

            def prover = :CodeRoutes

            # A code's token, one purpose per role it is sent for: a
            # sign-in's code confirms nothing.
            def purposes = ROLES.map { [purpose(it), 600, :ways] }

            # The token purpose of a code sent for `role`.
            def purpose(role) = "#{KIND}.#{role}"

            def off = :code_off

            def holds?(user, body, role, context)
                proved if prover_in(context).holds?(user, body[field(role)],
                                                    body["sent"], role)
            end

            # A code its token sent for `role`, checked before the
            # change's transaction (its guess counted), as an app's is
            # (Totp#checked); the token spent by #spent!, inside it.
            def checked(user, body, role, context)
                sent = body["sent"]
                held = prover_in(context).code_held?(user, body[field(role)],
                                                     sent, role)
                Sent.new(sent:, role:) if held
            end

            def spent!(checked, _store, context)
                proved if prover_in(context).code_spent!(checked.sent,
                                                         checked.role)
            end

            # A code checked (#checked): the token it was sent with,
            # and for what.
            Sent = Data.define(:sent, :role)

            # A refused code's token, spent alone once its guesses are
            # out: closed for good, whatever the throttle forgets.
            def refused(user, role, context)
                prover_in(context).refused_spent!(user, role)
            end
        end
    end
end
