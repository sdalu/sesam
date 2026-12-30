# frozen_string_literal: true

module Sesam
    module Web
        # What confirming the caller takes (Confirm's): what they can
        # give, and of it what is asked, said to a page (GET /session)
        # and checked (Confirm#checking) by the same predicate.
        module ConfirmAsked
            # What confirming the caller takes, in `store` (held open by
            # the caller, which every check here reads: a store that is a
            # lock is taken once): the kinds any one of which does, in
            # order, among what they can give (#confirm_usable), as `by`
            # says or the application (confirm_by, told the change's
            # `kind`, a Change's: the application's own as
            # confirm! is given it, nil for none); []
            # where nothing can (the LAN, a marked session, a key with
            # nothing beside it).
            def confirmation(store, by = nil, kind = nil)
                asked_of(confirm_usable(store), by, kind)
            end

            # What the caller can confirm by: a kind a list names
            # (Settings#confirms: a way in no page offers is not asked
            # for) that they can give; else "fresh", a recent sign-in
            # of their own (Proofs.of_session), where their session gives
            # a moment (a key gives none). Only else: a session left open
            # must not stand in for a proof a body would carry, so no
            # `by` nor confirm_by can ask it beside one.
            def confirm_usable(store)
                admitted = sesam_request
                return [] unless admitted.credential?
                return [] if admitted.caller.marked?
                proofs = confirmable.select do |proof|
                    proof.usable?(admitted.who, store, :confirm, sesam)
                end
                proofs.concat(Proofs.of_session) if
                    proofs.empty? && admitted.caller.issued
                proofs.map(&:kind)
            end

            # What may confirm a caller who can give it: whatever the
            # lists name (Settings#confirms), in their order.
            def confirmable = sesam.confirms.map { Proofs[it] }

            # The kinds confirming by the session alone, as text.
            def fresh = Proofs.of_session.map(&:kind)

            private

            # Of `usable`, what `by` asks or the application
            # (#confirm_by), checked either way (Part#named!).
            def asked_of(usable, by, kind)
                named!(Array(by || confirm_by(usable, kind)),
                       [*sesam.confirms, *fresh],
                       by ? "confirm!'s by" : "confirm_by",
                       "Settings#confirms nor fresh") & usable
            end

            # What the application asks of `usable` for a change of
            # `kind`, not asked where nothing is usable (the LAN, a
            # marked session: nobody to confirm); told a frozen copy: a
            # hook appending to what it is told must not widen what is
            # enforced.
            def confirm_by(usable, kind)
                return [] if usable.empty?
                hook(:confirm_by, sesam_request.who, usable.dup.freeze, kind)
            end

            # Nothing asked that the caller can give: 403 proof_required
            # where nothing can confirm them (a sign-in of their own
            # would be the way), confirmation_unavailable where what
            # they can give is not what is asked (signing in again gives
            # nothing more).
            def unavailable!(usable)
                sesam_request.refuse(403, :proof_required) if usable.empty?
                sesam_request.refuse(403, :confirmation_unavailable)
            end
        end
    end
end
