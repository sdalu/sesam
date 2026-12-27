# frozen_string_literal: true

module Sesam
    class Proofs
        # A password: a way in, and what confirms a change where its
        # user has one. A wrong one is a sign-in's failure.
        class Password < Proof
            KIND = "password"
            ROLES = %i[first confirm].freeze

            def field(role) = role == :confirm ? "current" : nil

            def usable?(user, store) = Users.new(store).password?(user)

            def holds?(user, body, role, context)
                proved if context.password_holds?(user, body[field(role)])
            end

            # The password a user had, dropped by a reset where
            # Settings#reset_password says for the invitation's kind: an
            # invitation spent on a password then sets the new one, the
            # resets running first.
            def reset(invite, store, settings)
                return unless settings.drops?(:reset_password, invite)
                Users.new(store).unpassword!(invite.user)
            end

            def bound(_role)
                Bound.new(keys: :sign_in, limit: :credential,
                          forgets: %i[credential sign_in second],
                          refusal: :current_password_refused)
            end
        end
    end
end
