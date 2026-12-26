# frozen_string_literal: true

module Sesam
    class Proofs
        # A sign-in of the caller's own, recent enough (fresh_for):
        # what confirms a change where there is nothing else to give.
        class Fresh < Proof
            KIND = "fresh"
            ROLES = %i[confirm].freeze
        end
    end
end
