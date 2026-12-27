# frozen_string_literal: true

module Sesam
    module Web
        # A change of a user's way in, or of what the application guards
        # by sesam_confirm!'s block: the user as kept (Users#named, never
        # a body's spelling), what the change is (`purpose`: the kind
        # sesam_notify is told, nil for the application's own), the
        # proofs that confirmed it (Proof::Proved, as Confirm checks
        # them), the caller (`client`, nil on a route open to all) and
        # the user's generations as they were read (`gens`).
        #
        # #commit is one transaction: the guard first, renewing the
        # user's ways generation where it is still the one read, then
        # the block (the proofs' spends and the change itself), then
        # sesam_changed. The guard's write takes the user's row on every
        # store, so two changes of one user run in turn, and the second,
        # its generation gone, is refused rather than kept over the
        # first.
        class Change
            attr_reader :user, :purpose, :proofs, :client, :gens

            def initialize(request, name, purpose = nil)
                @request = request
                @purpose = purpose
                @client = request.caller
                @proofs = []
                @user, @gens = request.settings.with_users do |users|
                    kept = users.named(name)
                    [kept || name.to_s, kept && users.gens(kept)]
                end
            end

            # The proofs' kinds, as a session's `how` says them.
            def how = @proofs.map(&:kind).join(" ")

            # `proof` (Proof::Proved) among those confirming the change.
            def proved(proof) = @proofs << proof

            # The block's value, given the store, in the change's
            # transaction; 409 change_conflict where the user's ways
            # changed since they were read (or the user is gone), 409
            # change_refused where the application rolled it back
            # (store.rollback! in sesam_changed): nothing is said done
            # that was not kept.
            def commit(&)
                kept = @request.changing do |store|
                    store.transaction { [run(store, &)] }
                end
                @request.refuse(409, :change_refused) unless kept
                kept.first
            end

            private

            # A change of a way in (a purpose said) withdraws the user's
            # recovery links with it (Users#recovery_withdrawn!): one
            # mailed before must not undo what was just set.
            def run(store)
                guard!(store)
                result = yield store
                if @purpose
                    @request.settings.users_in(store)
                            .recovery_withdrawn!(@user)
                end
                @request.hook(:sesam_changed, @user, store)
                result
            end

            # The ways generation renewed where it is the one read; a
            # refusal, which rolls the transaction back, else.
            def guard!(store)
                seen = @gens&.ways
                renewed = { ways_gen: Store.random_id }
                taken = seen && store.update(:users, renewed, name: @user,
                                                              ways_gen: seen)
                @request.refuse(409, :change_conflict) unless taken == 1
            end
        end
    end
end
