# frozen_string_literal: true

require "monitor"

require "sesam/json_store/disk"

module Sesam
    class JsonStore
        # A document's transactions: the outermost read fresh under an
        # exclusive flock on the sidecar PATH.lock and the store's
        # monitor, written back only if something changed, then what
        # waited for its commit run; one inside another joins it.
        # JsonStore holds @path, @monitor and @doc (the document while a
        # transaction is open).
        module Transactions
            # A transaction inside another joins it: no savepoint, so a
            # rollback undoes the outermost one whole; nil, whatever the
            # block's value, where one was asked and swallowed inside.
            def transaction
                joined(false) do
                    value = yield
                    value unless @undone
                end
            end

            def in_transaction?
                whole!
                @monitor.mon_owned? && !@doc.nil?
            end

            # The block run once the outermost transaction keeps its writes,
            # dropped where it keeps none; at once outside a transaction.
            # No nested block rolls back alone (no savepoint), so none
            # drops a hook alone either.
            def after_commit(&block)
                return block.call unless in_transaction?
                @after << block
                nil
            end

            # The block run where the outermost transaction keeps none of
            # its writes; nothing outside a transaction.
            def after_rollback(&block)
                @rolled << block if in_transaction?
                nil
            end

            def rollback!
                unless in_transaction?
                    raise Error, "rollback! outside a transaction"
                end
                # Kept in mind: an application rescuing it goes on.
                @undone = true
                raise Rollback
            end

            # In a process just forked (Forks), the transaction open at
            # the fork is the parent's: its document and hooks are
            # forgotten here, and the lock's file closed, never unlocked,
            # the lock being one for both processes. The monitor is a new
            # one, its holder's thread not running here. Where the forking
            # thread is itself inside the transaction, its block goes on
            # here too, and no call is taken until it is left (#whole!).
            def forked!
                @lock&.close
                @lock = @doc = nil
                @undone = false
                unhooked
                @monitor = Monitor.new
                @severed = Thread.current.equal?(@holder)
            end

            private

            # Error in the block of a transaction a fork left to the
            # parent: a write there would be kept apart from those before
            # it.
            def whole!
                return unless @severed
                raise Error, "this process was forked inside a transaction, " \
                             "which is its parent's: leave its block first"
            end

            # The block's value, read in the transaction open, or in one of
            # its own: what is there, after a rollback swallowed inside
            # too (#transaction answers nil then).
            def read(&) = joined(false, &)

            # One write of the store's own: a transaction where none is
            # open. Called by a thread being killed already, it is kept,
            # being whole, as the one statement it is on Sequel: what an
            # ensure undoes (a link whose mail was cut) is undone.
            def written(&) = joined(dying?, &)

            # The block in the transaction open, or in one of its own,
            # kept by a thread being killed where `dying`. What waited for
            # that one's end (#after_commit, or #after_rollback) runs once
            # the store is let go of, by this thread and by this process:
            # it may wait for another thread calling the store, or open a
            # transaction of its own (Store::Waiting).
            def joined(dying, &)
                whole!
                waiting = Store::Waiting.new
                @monitor.synchronize do
                    @doc ? yield : committed(dying, waiting, &)
                end
            ensure
                waiting&.run
            end

            # Whether Thread#kill, or the process's exit, is ending this
            # thread, which now runs its ensures.
            def dying? = Thread.current.status == "aborting"

            # The outermost transaction: the block's value, nil where it
            # rolled back. `waiting` is given what was queued for its commit
            # (#after_commit) where it kept its writes, for its rollback
            # (#after_rollback) where it kept none.
            def committed(dying, waiting, &)
                begun(dying)
                alone { run(&) }
            ensure
                waiting.concat(@kept ? @after : @rolled)
                @after = @rolled = @holder = nil
                @severed = @undone = false
            end

            # What the outermost transaction of this thread knows of itself.
            def begun(dying)
                @holder = Thread.current
                @dying = dying
                @kept = @undone = false
                unhooked
            end

            # No block waiting for a commit or a rollback.
            def unhooked
                @after = []
                @rolled = []
            end

            # Kept on every way out but an exception: a block left early
            # (return, break, throw) keeps its writes, as Sequel does; a
            # rollback, an error or a killed thread, none.
            def run
                @doc = Disk.read(@path)
                before = Marshal.load(Marshal.dump(@doc))
                yield
            rescue Rollback
                @doc = nil
            rescue Exception # rubocop:disable Lint/RescueException
                @doc = nil
                raise
            ensure
                settle(before)
            end

            # Out of the transaction before writing: a write that fails must
            # not leave the next call taking itself for a nested one.
            # A thread being killed (Thread#kill runs ensure, no rescue)
            # keeps nothing, as Sequel rolls such a one back, its block cut
            # anywhere; but a write begun by one already dying (#written).
            # Nor does one rolled back, whoever rescued the rollback.
            def settle(before)
                cut = dying? && !@dying
                doc = @doc unless @undone || cut
                @doc = nil
                Disk.write(@path, doc) unless doc.nil? || doc == before
                @kept = !doc.nil?
            end
        end
    end
end
