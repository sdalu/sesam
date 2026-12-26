# frozen_string_literal: true

module Sesam
    class Proofs
        # A password: a way in, and what confirms a change where its
        # user has one.
        class Password < Proof
            KIND = "password"
            ROLES = %i[first confirm].freeze
        end
    end
end
