# frozen_string_literal: true

module Sesam
    # What may be asked besides the ways in (Settings `proofs`): as a
    # second factor after a sign-in, or to confirm a change, where the
    # application says (Sinatra::Hooks); and what each wants, checked
    # once: a Passkey for passkeys, a Totp for an authenticator app,
    # and a session for any, since each ends in one. A Passkey is given
    # only where passkeys sign in (`accept`) or prove.
    class Factors
        PROOFS = %w[passkey totp code].freeze

        # What a reset by invitation does to a second factor kept apart
        # from the ways in (a TOTP enrolment): drop it (a lost phone
        # never locks its user out), or keep it.
        RESETS = %w[drop keep].freeze

        attr_reader :proofs, :passkey, :totp

        # set: the Settings given (proofs, passkey, totp); accept,
        # session: as Settings holds them.
        def initialize(set, accept:, session:)
            @accept = accept
            @session = session
            @proofs = proofs_of(set[:proofs])
            @passkey = passkey_of(set[:passkey])
            @totp = totp_of(set[:totp])
            freeze
        end

        private

        # The proofs offered (PROOFS), each ending in a session.
        def proofs_of(given)
            proofs = Array(given).map(&:to_s)
            unknown = proofs - PROOFS
            unless unknown.empty?
                refuse("proofs: among #{PROOFS.join(", ")}, not " \
                       "#{unknown.join(", ")}")
            end
            return proofs.uniq.freeze if proofs.empty? || @session
            refuse("proofs: a proof ends in a session, and there is no " \
                   "session")
        end

        # The Totp, kept where TOTP is a proof, and wanted there.
        def totp_of(totp)
            return nil unless @proofs.include?("totp")
            return totp if totp.is_a?(Totp)
            refuse("proofs: totp, and no totp given (a Sesam::Totp)")
        end

        # The Passkey, wanted where passkeys sign in or prove.
        def passkey_of(passkey)
            if @proofs.include?("passkey") && !passkey
                refuse("proofs: passkey, and no passkey given")
            end
            return nil unless passkey
            unused!
            return passkey if @session
            refuse("passkey: passkeys end in a session, and there is no " \
                   "session")
        end

        # A Passkey given where neither `accept` nor `proofs` would use
        # it: refused, not dropped, as a setting that does nothing.
        def unused!
            return if @accept.include?("passkey") || @proofs.include?("passkey")
            refuse("passkey: given, and neither accept nor proofs names " \
                   "passkey")
        end

        def refuse(said) = raise(Settings::Error, said)
    end
end
