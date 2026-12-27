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

            def passkey_refused(name, role)
                @request.part(PasskeyRoutes).refused_spent!(name, role.to_s)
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
        # (Request#fresh!), or confirmed for a change of a way in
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
            # among them (Request#fresh!, `within` bounding nothing
            # else), else 403
            # confirmation_required, saying by what, uncounted. The LAN
            # and a marked session are refused (Request#user!), as is a
            # caller nothing can confirm (proof_required).
            def caller!(given, by:, within:)
                body!(given)
                name = sesam_request.user!
                sesam_request.changing do |store|
                    sesam_request.held!(store)
                    confirmed!(store, name, given, confirmation(store, by),
                               within)
                end
                name
            end

            # The caller's name, confirmed as #caller! does, by a session
            # of their own (Request#session_user!): for a way in about to
            # change, which a key changes none of.
            def way_in_caller!(given)
                sesam_request.session_user!
                caller!(given, by: nil, within: sesam.fresh_for)
            end

            # The block's value, the caller confirmed as #caller! does and
            # the block given their name and the store, both in one
            # Change of `purpose` (Change#commit): the confirmation's
            # spends are kept only with the change, and a change refused
            # keeps nothing of either, but what a refused proof spends
            # alone (Proof#refused: a passkey's ceremony).
            def changed!(given, purpose = nil, by: nil,
                         within: sesam.fresh_for)
                body!(given)
                change = Change.new(sesam_request, sesam_request.user!, purpose)
                change.commit do |store|
                    kinds = confirmation(store, by, purpose)
                    change.proved(confirmed!(store, change.name, given,
                                             kinds, within))
                    yield change.name, store
                end
            ensure
                refused_spent
            end

            # What confirming the caller takes, in `store` (held open by
            # the caller, which every check here reads: a store that is a
            # lock is taken once): the kinds any one of which does, in
            # order, among what they can give (#confirm_usable), as `by`
            # says or the application (sesam_confirm_by, told the change's
            # `purpose`, a Change's: nil for the application's own); []
            # where nothing can (the LAN, a marked session, a key with
            # nothing beside it).
            def confirmation(store, by = nil, purpose = nil)
                usable = confirm_usable(store)
                asked = by || sesam_confirm_by(sesam_request.who, usable,
                                               purpose)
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
            # a page that forgot it spends no try. Any one of `kinds`
            # (#confirmation) confirms; a fresh sign-in, within `within`
            # seconds. The proof held (Proof::Proved).
            def confirmed!(store, name, given, kinds, within)
                sesam_request.refuse(403, :proof_required) if kinds.empty?
                proofs = kinds.map { Proofs[it] }
                held = held_of(store, name, proofs, given, within) and
                    return held
                sesam_request.refuse(403, :confirmation_required,
                                     sole_field(proofs), by: kinds.join(" "))
            end

            private

            # `proof` refused, as `bound` says, and kept to spend what it
            # spends alone (#refused_spent) once its change rolled back.
            def refused!(proof, bound)
                @refused = proof
                sesam_request.refuse(403, bound.refusal)
            end

            # What the proof refused spends alone (Proof#refused).
            def refused_spent
                @refused&.refused(sesam_request.who, :confirm,
                                  ProofContext.new(sesam_request, nil))
            end

            def body!(given)
                return if given.is_a?(Hash)
                raise TypeError, "sesam_confirm!: the request's body, " \
                                 "a Hash, not #{given.class}"
            end

            # The proof of `proofs` held: the first `given` carries,
            # checked; else, where one of them is none a body carries, a
            # fresh sign-in (#fresh!); nil where none is given.
            def held_of(store, name, proofs, given, within)
                proof = proofs.find { given_in?(given, it) }
                return confirmed_by!(store, name, proof, given) if proof
                fresh!(within) unless proofs.all? { it.field(:confirm) }
            end

            # A fresh sign-in of the caller's (Request#fresh!), as a
            # proof held.
            def fresh!(within)
                sesam_request.fresh!(within:)
                Proof::Proved.new(kind: Proofs::Fresh.kind,
                                  at: Stamp.time(sesam_request.caller.issued))
            end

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
                refused!(proof, bound) unless held
                limits.bound_forgotten!(name, bound)
                held
            end
        end
    end
end
