# frozen_string_literal: true

module Sesam
    class Proofs
        # A code mailed by the application: a second proof, or one
        # confirming a change; asked only where the application says,
        # since only it can send one.
        class Code < Proof
            KIND = "code"
            ROLES = %i[second confirm].freeze

            # What a code is made for, by role: a sign-in's confirms
            # nothing.
            WHY = { second: :sign_in, confirm: :confirm }.freeze

            def field(_role) = "code"

            # The token the code was sent with (`sent`).
            def extras(_role) = ["sent"]

            def default?(_role) = false

            def holds?(user, body, role, context)
                proved if context.code_holds?(user, body[field(role)],
                                              body["sent"], WHY.fetch(role))
            end
        end
    end
end
