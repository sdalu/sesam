# frozen_string_literal: true

module Sesam
    class Proofs
        # A code mailed by the application: a second proof, or one
        # confirming a change.
        class Code < Proof
            KIND = "code"
            ROLES = %i[second confirm].freeze
        end
    end
end
