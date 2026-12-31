# frozen_string_literal: true

module Sesam
    module Web
        # The writes of an Output's that may reach no answer: those
        # waiting for a commit (#committed), and those taken back, by a
        # step that raised (#undone!) or an answer replaced (#dropped!),
        # each told so where it has a Fate. Part of Output.
        module Unsent
            # A write waiting for the commit of a store's transaction
            # (#committed): the store, the block making it, its
            # place (#mark), and the fate it has if it is never made.
            Awaited = Data.define(:store, :write, :place, :fate)

            # The block (making writes of this Output's: a sign-in's
            # cookie) run once `store`'s transaction commits
            # (Store#after_commit: at once outside one), or where the
            # answer is made while that transaction is still open around
            # it (#settled!: an application's transaction around the
            # request, which commits once the answer is made), once
            # either way; never where the transaction or the savepoint
            # it was asked in rolled back before the answer is made
            # (Store#after_rollback). One rolled back after the answer
            # was made (the transaction around the request) cannot be
            # taken back: the cookie went with the answer.
            def committed(store, fate: nil, &write)
                awaited = Awaited.new(store:, write:, place: placed, fate:)
                (@awaited ||= []) << awaited
                store.after_rollback { @awaited&.delete(awaited) }
                store.after_commit do
                    write.call if @awaited&.delete(awaited)
                end
            end

            # The writes made since `mark` (#mark) taken back unwritten:
            # those of a step of the application's that raised, which
            # reach no answer, those waiting for a commit (#committed)
            # among them; none made before it, either kind.
            def undone!(mark)
                late = ->(write) { write.place >= mark }
                gone = [*@writes, *@awaited].select(&late)
                @writes.reject!(&late)
                @awaited&.reject!(&late)
                Fate.of(gone, :dropped)
                nil
            end

            # Every write taken back unwritten: the answer they were made
            # for was replaced, by an exception that left the front's
            # dispatch, and no answer made in its place (a middleware's
            # 500) carries one.
            def dropped!
                gone = [*@writes, *@awaited, *@taken]
                @writes = []
                @awaited = nil
                @taken = nil
                Fate.of(gone, :dropped)
                nil
            end

            # The answer the writes were applied to (Output#applied!)
            # stands, nothing of sesam's past it to replace it: what
            # follows from each is met (Fate). Applied is not enough: an
            # after hook of Roda's may still refuse over the answer.
            def stood!
                taken = @taken or return
                @taken = nil
                Fate.of(taken, :sent)
                nil
            end

            private

            # The writes waiting for a commit (#committed) made where
            # their store's transaction is still open as the answer is
            # made, around it; none where it, or the savepoint they were
            # asked in, rolled back (#committed took them). None waits
            # past the answer.
            def settled!
                awaited = @awaited or return
                @awaited = nil
                awaited.each { it.write.call if it.store.in_transaction? }
            end
        end
    end
end
