# frozen_string_literal: true

module Sesam
    class Settings
        # How the ways in are checked (Checks' rule: refused when the
        # Settings is made): what is accepted, what is offered as a
        # proof, and the Passkey they need, so that nothing advertised
        # answers 404 and nothing given goes unused.
        module WayChecks
            # What is accepted (Accept): as given, or unless given every
            # way in that answers (#accepted_by_default). A browser's way
            # in (a password, a passkey) said where there is no session
            # is refused: it would sign in to nothing; passkeys said
            # where no Passkey is given too: nothing advertised answers
            # 404. Accept's own refusal is a setting's (Error), for a
            # caller rescuing Settings::Error to catch it.
            def accept_of(given, session, passkey)
                return accepted_by_default(session, passkey) if given.nil?
                accept = given.is_a?(Accept) ? given : accept!(given)
                unless session || accept.sign_in.empty?
                    raise Error, "accept: #{accept.sign_in.join(", ")} " \
                                 "wants a session, and there is none"
                end
                return accept if passkey || !accept.include?("passkey")
                raise Error, "accept: passkey wants a passkey, and none " \
                             "is given"
            end

            # An Accept of `given`, refused as a setting: Accept's
            # messages name it already ("accept: ").
            def accept!(given)
                Accept.new(given)
            rescue Accept::Error => e
                raise Error, e.message
            end

            # Every way in where there is a session, passkeys only where
            # a Passkey is given; keys alone where there is no session.
            def accepted_by_default(session, passkey)
                return Accept.new(%w[key]) unless session
                Accept.new(passkey ? Accept::ALL : Accept::ALL - %w[passkey])
            end

            # The proofs offered (Proofs), each ending in a session.
            def proofs_of(given, session)
                proofs = Proofs.new(given)
                return proofs if proofs.empty? || session
                raise Error, "proofs: a proof ends in a session, and " \
                             "there is no session"
            rescue ArgumentError => e
                raise Error, e.message
            end

            # The Passkey, kept where passkeys sign in (`accept`) or prove
            # (`proofs`), and refused where neither would use it (a setting
            # that does nothing) or there is no session for it to end in.
            def passkey_of(passkey, accept, proofs, session)
                return nil unless passkey
                unless accept.include?("passkey") || proofs.offers?("passkey")
                    raise Error, "passkey: given, and neither accept " \
                                 "nor proofs names passkey"
                end
                session or raise Error, "passkey: passkeys end in a " \
                                        "session, and there is no session"
                passkey!(passkey)
            end

            # `given`, a Sesam::Passkey: none is, where sesam/passkey
            # (and webauthn with it) was never loaded.
            def passkey!(given)
                return given if defined?(Sesam::Passkey) &&
                                given.is_a?(Sesam::Passkey)
                raise Error, "passkey: a Sesam::Passkey, not a #{given.class}"
            end
        end
    end
end
