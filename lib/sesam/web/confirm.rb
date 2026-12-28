# frozen_string_literal: true

module Sesam
    module Web
        # What a Proof checks through (Proof#holds?): its prover, the
        # request's Part that Proof#prover names, which checks and spends
        # in the request's store (Request#store: the one it holds open,
        # if any).
        class ProofContext
            def initialize(request)
                @request = request
            end

            # The prover of `proof` (Proof#prover), the request's.
            def prover(proof) = @request.part(Web.const_get(proof.prover))
        end

        # Who the caller is by their own proof, for what only they may
        # do: a user (Request#user!), recently signed in
        # (Request#fresh!), or confirmed for a change of a way in
        # (#caller!), which a password change and a passkey's
        # are too. One rule, so that a session or a key left somewhere
        # is never enough to move the account's way back in elsewhere.
        class Confirm < Part
            include ConfirmSpend

            # The caller's name, confirmed for a sensitive change (a new
            # mail address, which can reset a password) as a password
            # change is, by one of the proofs `by` names (#confirmation:
            # what the application asks, sesam_confirm_by unless said),
            # read from `given` (the request's body, a Hash) under sesam's
            # names (Proof#field). The first of those it holds is
            # checked: a wrong password is current_password_refused,
            # counted as a sign-in's; a wrong passkey passkey_refused,
            # another wrong proof second_refused, each counted as a
            # second's; any counted by the caller's
            # credential too (Limits#confirm_limit). None held: a
            # proof of the last `within` seconds where a fresh sign-in is
            # among them (Request#fresh!, `within` bounding nothing
            # else), else 403
            # confirmation_required, saying by what, uncounted. The LAN
            # and a marked session are refused (Request#user!), as is a
            # caller nothing can confirm (proof_required). `kind` is
            # what sesam_confirm_by is told: the change's, the
            # application's own as sesam_confirm! is given it; with a `by`
            # that is not false or nil too, ArgumentError, as nothing
            # would be told it.
            def caller!(given, by:, within:, kind: nil)
                body!(given)
                untold!(by, kind)
                name = sesam_request.user!
                held = checking(name, given, by, kind, within)
                @confirmed = spent_checked!(name, held)
                name
            ensure
                refused_spent
            end

            # The generations a confirmation (#caller!) held: the
            # caller's, as Request#held! found them still theirs in the
            # transaction spending its proof. A token issued after it is
            # bound to them, never to ones read again: a reset between
            # the two leaves a token no later read accepts.
            def confirmed_gens = sesam_request.caller.gens

            # The proof a confirmation (#caller!) held (Proof::Proved):
            # what a change made at a later call records
            # (CarriedProof).
            attr_reader :confirmed

            # The caller's name, confirmed as #caller! does, by a session
            # of their own (Request#session_user!): for a way in about to
            # change, which a key changes none of, `kind` saying which
            # (:passkey_added, :totp_added) to sesam_confirm_by.
            def way_in_caller!(given, kind)
                sesam_request.session_user!
                caller!(given, by: nil, within: sesam.fresh_for, kind:)
            end

            # The block's value, the caller confirmed as #caller! does and
            # the block given their name and the store, both in one
            # Change of `kind` (Change#commit): the confirmation's
            # spends are kept only with the change, and a change refused
            # keeps nothing of either, but what a refused proof spends
            # alone (Proof#refused: a passkey's ceremony). `prepare`,
            # where given, is the costly making of the new state (a new
            # password's hash): called once the proofs are checked
            # (#checking, throttled) and before the change's
            # transaction, so a wrong proof or a caller refused costs
            # none of it and no write lock waits it out; its value is
            # the block's third argument.
            def changed!(given, kind = nil, by: nil,
                         within: sesam.fresh_for, prepare: nil)
                body!(given)
                change = Change.new(sesam_request, sesam_request.user!, kind)
                held = checking(change.name, given, by, change.kind, within)
                prepared = prepare&.call
                change.commit do |store|
                    change.proved(spent_held!(change.name, held, store))
                    yield change.name, store, prepared
                end
            ensure
                refused_spent
            end

            # What confirming the caller takes, in `store` (held open by
            # the caller, which every check here reads: a store that is a
            # lock is taken once): the kinds any one of which does, in
            # order, among what they can give (#confirm_usable), as `by`
            # says or the application (sesam_confirm_by, told the change's
            # `kind`, a Change's: the application's own as
            # sesam_confirm! is given it, nil for none); []
            # where nothing can (the LAN, a marked session, a key with
            # nothing beside it).
            def confirmation(store, by = nil, kind = nil)
                usable = confirm_usable(store)
                asked = by || sesam_confirm_by(sesam_request.who, usable,
                                               kind)
                named!(Array(asked), [*sesam.confirms, *fresh],
                       by ? "sesam_confirm!'s by" : "sesam_confirm_by",
                       "Settings#confirms nor fresh") & usable
            end

            # What the caller can confirm by: a kind a list names
            # (Settings#confirms: a way in no page offers is not asked
            # for) that they can give; "fresh", a recent sign-in
            # of their own (Proofs.of_session), where their session gives
            # a moment (a key gives none).
            def confirm_usable(store)
                admitted = sesam_request
                return [] unless admitted.credential?
                return [] if admitted.caller.marked?
                proofs = confirmable.select do |proof|
                    proof.usable?(admitted.who, store, :confirm)
                end
                proofs.concat(Proofs.of_session) if admitted.caller.issued
                proofs.map(&:kind)
            end

            # What may confirm a caller who can give it: whatever the
            # lists name (Settings#confirms), in their order.
            def confirmable = sesam.confirms.map { Proofs[it] }

            # The kinds confirming by the session alone, as text.
            def fresh = Proofs.of_session.map(&:kind)

            # What `name` gives to be confirmed (#sesam_confirm!),
            # checked before any transaction (Proof#checked: writing
            # nothing for a costly one), among what the caller can give
            # as `by` and `kind` say (#confirmation): what
            # #spent_held! spends. With no password nor passkey to give,
            # a fresh proof instead: a password set gives the session again,
            # newly stamped, and a stale one held by someone else must
            # not come out of it as a fresh proof. A proof not given is
            # no guess: it is not counted, so a page that forgot it
            # spends no try. Any one of the kinds confirms; a fresh
            # sign-in, within `within` seconds (Proof::Proved, as it is).
            def checking(name, given, by, kind, within)
                asked = store { confirmation(it, by, kind) }
                sesam_request.refuse(403, :proof_required) if asked.empty?
                proofs = asked.map { Proofs[it] }
                held = held_of(name, proofs, given, within) and
                    return held
                sesam_request.refuse(403, :confirmation_required,
                                     sole_field(proofs), by: asked.join(" "))
            end

            private

            # The caller's generations checked (Request#held!), their
            # row locked, and the proof `held` spent, in one transaction:
            # a reset meanwhile waits, or is seen and refused.
            def spent_checked!(name, held)
                sesam_request.changing do |store|
                    store.transaction do
                        sesam_request.held!(store)
                        spent_held!(name, held, store)
                    end
                end
            end

            # `proof` refused, as `bound` says, and kept to spend what it
            # spends alone (#refused_spent) once its change rolled back.
            def refused!(proof, bound)
                @refused = proof
                sesam_request.refuse(403, bound.refusal)
            end

            # What the proof refused spends alone (Proof#refused).
            def refused_spent
                @refused&.refused(sesam_request.who, :confirm,
                                  ProofContext.new(sesam_request))
            end

            def body!(given)
                return if given.is_a?(Hash)
                raise TypeError, "sesam_confirm!: the request's body, " \
                                 "a Hash, not #{given.class}"
            end

            # A kind given with `by` and no block (no change) reaches
            # nothing: sesam_confirm_by, the one it would be told, is not
            # asked where `by` holds anything (#confirmation's test).
            def untold!(by, kind)
                return if !by || kind.nil?
                raise ArgumentError, "sesam_confirm!: kind: with by: " \
                                     "and no block is told to nobody"
            end

            # The proof of `proofs` held: the first `given` carries,
            # checked; else, where one of them is none a body carries, a
            # fresh sign-in (#fresh!); nil where none is given.
            def held_of(name, proofs, given, within)
                proof = proofs.find { given_in?(given, it) }
                return confirmed_by!(name, proof, given) if proof
                session = proofs.find { it.field(:confirm).nil? }
                fresh!(session, within) if session
            end

            # A fresh sign-in of the caller's (Request#fresh!), as a
            # proof held of `session` (a kind no body carries).
            def fresh!(session, within)
                sesam_request.fresh!(within:)
                Proof::Proved.new(kind: session.kind,
                                  at: Stamp.time(sesam_request.caller.issued))
            end

            # Whether `given` carries `proof` (its field) for a confirmation.
            def given_in?(given, proof)
                field = proof.field(:confirm)
                !field.nil? && !given[field].nil?
            end

            # The field to name where one proof alone is asked and it is a
            # way in's (Proof#way_in?: a password, a passkey): what a page
            # asks for when nothing else would do.
            def sole_field(proofs)
                proofs.first.field(:confirm) if
                    proofs.one? && proofs.first.way_in?
            end
        end
    end
end
