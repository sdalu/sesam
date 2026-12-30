# frozen_string_literal: true

module Sesam
    module Web
        # A password as a proof (Proofs::Password#prover): what confirms
        # a change where its user has one, and what signs one in where
        # it is another's to check (#right?). Part of SessionRoutes,
        # whose passwords it reads.
        module PasswordProof
            # Whether `current` is `name`'s password; 403
            # confirmation_required (saying by what) where it is no text.
            def holds?(name, current)
                unless current.is_a?(String)
                    sesam_request.refuse(403, :confirmation_required,
                                         "current", by: own_proof.kind)
                end
                return right?(name, current) if sesam.passwords_asked?
                with_users { it.password_match?(name, current) }
            end

            # Whether `password` is `name`'s, as who keeps it says (the
            # hook check_password), the store let go of meanwhile; 503
            # where it cannot say, which counts no failure, and
            # Sesam::Error for an answer it has none of, never read as a
            # yes. An empty one is refused here: a directory may take a
            # bind without a password for an anonymous one, and answer
            # that it went well. The hook is given frozen copies: one
            # edited in place would change what is read after it.
            def right?(name, password)
                return false unless password.is_a?(String) && !password.empty?
                case said = hook(:check_password, *[name, password]
                                 .map { it.dup.freeze })
                when :right then true
                when :wrong then false
                when :unavailable
                    sesam_request.refuse(503, :password_unavailable)
                else unsaid!(said)
                end
            end

            private

            def unsaid!(said)
                raise Sesam::Error, "check_password returned a " \
                                    "#{said.class} that is not :right, " \
                                    ":wrong or :unavailable"
            end
        end
    end
end
