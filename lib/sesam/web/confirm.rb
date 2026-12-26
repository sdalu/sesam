# frozen_string_literal: true

module Sesam
    module Web
        # What a Proof checks through (Proof#holds?): the web's side of
        # each kind's check, in `store` (held open by the caller, or nil
        # for one opened for each check).
        class ProofContext
            def initialize(request, store)
                @request = request
                @store = store
            end

            # Whether `current` is `name`'s password; 403
            # confirmation_required (saying by what) where it is no text.
            def password_holds?(name, current)
                unless current.is_a?(String)
                    @request.refuse(403, :confirmation_required, "current",
                                    by: Proofs::Password.kind)
                end
                users = @request.settings.users_in(@store)
                users.password_match?(name, current)
            end

            def passkey_holds?(name, credential, role)
                @request.part(PasskeyRoutes).holds?(name, credential, role.to_s,
                                                    @store)
            end

            def totp_holds?(name, code)
                @request.part(TotpRoutes).holds?(name, code, @store)
            end

            def code_holds?(name, code, sent, why)
                @request.part(CodeRoutes).holds?(name, code, sent, why, @store)
            end
        end

        # Who the caller is by their own proof, for what only they may
        # do: a user (Request#user!), recently signed in
        # (Request#proof!), or confirmed for a change of a way in
        # (#caller!), which a password change and a passkey's
        # are too. One rule, so that a session or a key left somewhere
        # is never enough to move the account's way back in elsewhere.
        class Confirm < Part
            # The caller's name, confirmed for a sensitive change (a new
            # mail address, which can reset a password) as a password
            # change is, by one of the proofs `by` names (#confirmation:
            # what the application asks, sesam_confirm_by unless said),
            # read from `given` (the request's body, a Hash) under sesam's
            # names (Proof#field). The first of those it holds is
            # checked: a wrong password is current_password_refused,
            # counted as a sign-in's; another wrong proof second_refused,
            # counted as a second's; either counted by the caller's
            # credential too (Limits#confirm_limit). None held: a
            # proof of the last `within` seconds where a fresh sign-in is
            # among them (Request#proof!, `within` bounding nothing
            # else), else 403
            # confirmation_required, saying by what, uncounted. The LAN
            # and a marked session are refused (Request#user!), as is a
            # caller nothing can confirm (proof_required).
            def caller!(given, by:, within:)
                unless given.is_a?(Hash)
                    raise TypeError, "sesam_confirm!: the request's body, " \
                                     "a Hash, not #{given.class}"
                end
                name = sesam_request.user!
                sesam.store { confirmed!(it, name, given, by:, within:) }
                name
            end

            # What confirming the caller takes, in `store` (held open by
            # the caller, which every check here reads: a store that is a
            # lock is taken once): the kinds any one of which does, in
            # order, among what they can give (#confirm_usable), as `by`
            # says or the application (sesam_confirm_by); [] where nothing
            # can (the LAN, a marked session, a key with nothing beside
            # it).
            def confirmation(store, by = nil)
                usable = confirm_usable(store)
                asked = by || sesam_confirm_by(sesam_request.who, usable)
                Array(asked).map(&:to_s) & usable
            end

            # What the caller can confirm by: their password where they
            # have one and passwords are accepted (a password no page
            # offers is not asked for); a proof offered (Settings#proofs)
            # they can give; "fresh", a recent sign-in of their own, where
            # their session gives a moment (a key gives none).
            def confirm_usable(store)
                admitted = sesam_request
                return [] unless admitted.credential?
                return [] if admitted.caller.marked?
                proofs = [*password_asked, *sesam.proofs].select do |proof|
                    proof.usable?(admitted.who, store)
                end
                proofs << Proofs::Fresh.new if admitted.caller.issued
                proofs.map(&:kind)
            end

            # The password, asked where passwords are accepted.
            def password_asked
                password = Proofs::Password.new
                sesam.accept.include?(password.kind) ? [password] : []
            end

            # `name` confirmed (#sesam_confirm!), in `store`, held open
            # (a password change's, before its transaction). With no
            # password to give, a fresh proof instead: a password set
            # gives the session again, newly stamped, and a stale one
            # held by someone else must not come out of it as a fresh
            # proof. A proof not given is no guess: it is not counted, so
            # a page that forgot it spends no try.
            def confirmed!(store, name, given, by: nil, within: sesam.fresh_for)
                asking = sesam_request
                kinds = confirmation(store, by)
                asking.refuse(403, :proof_required) if kinds.empty?
                proofs = kinds.map { Proofs[it] }
                proof = proofs.find { given_in?(given, it) }
                return confirmed_by!(store, name, proof, given) if proof
                return asking.proof!(within:) unless
                    proofs.all? { it.field(:confirm) }
                asking.refuse(403, :confirmation_required, sole_field(proofs),
                              by: kinds.join(" "))
            end

            private

            # Whether `given` carries `proof` (its field) for a confirmation.
            def given_in?(given, proof)
                field = proof.field(:confirm)
                !field.nil? && !given[field].nil?
            end

            # The field to name where one proof alone is asked and it is the
            # password: what a page asks for when nothing else would do.
            def sole_field(proofs)
                proofs.first.field(:confirm) if
                    proofs.map(&:kind) == [Proofs::Password.kind]
            end

            # `name` confirmed by `proof`, as `given` holds it, in `store`,
            # its tries bounded as it says (Proof#bound): a wrong one
            # refused with its refusal; a right one forgets the credential's
            # failures (only its owner gives one, so a slip before it locks
            # nothing), and the name's here, as a sign-in's are.
            def confirmed_by!(store, name, proof, given)
                bound = proof.bound(:confirm)
                context = ProofContext.new(sesam_request, store)
                held = limits.bounded(name, bound) do
                    proof.holds?(name, given, :confirm, context)
                end
                return limits.bound_forgotten!(name, bound) if held
                sesam_request.refuse(403, bound.refusal)
            end
        end
    end
end
