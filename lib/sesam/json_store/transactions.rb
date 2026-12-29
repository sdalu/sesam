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
            # rollback undoes the outermost one whole.
            def transaction(&) = joined(false, &)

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

            # One write of the store's own: a transaction where none is
            # open. Called by a thread being killed already, it is kept,
            # being whole, as the one statement it is on Sequel: what an
            # ensure undoes (a link whose mail was cut) is undone.
            def written(&) = joined(dying?, &)

            # The block in the transaction open, or in one of its own,
            # kept by a thread being killed where `dying`.
            def joined(dying, &)
                whole!
                @monitor.synchronize { @doc ? yield : committed(dying, &) }
            end

            # Whether Thread#kill, or the process's exit, is ending this
            # thread, which now runs its ensures.
            def dying? = Thread.current.status == "aborting"

            # The outermost transaction, then what was queued for its commit
            # (#after_commit), run where it kept its writes, or for its
            # rollback (#after_rollback) where it kept none, once the lock is
            # let go: a block opening a transaction of its own takes the lock
            # afresh.
            def committed(dying, &)
                @holder = Thread.current
                @dying = dying
                @kept = false
                unhooked
                outermost(&)
            ensure
                run = @kept ? @after : @rolled
                @after = @rolled = @holder = nil
                @severed = false
                run.each(&:call)
            end

            # No block waiting for a commit or a rollback.
            def unhooked
                @after = []
                @rolled = []
            end

            def outermost(&)
                path = "#{@path}.lock"
                lock_made(path) unless File.exist?(path)
                File.open(path, File::RDWR) do |lock|
                    @lock = lock
                    lock.flock(File::LOCK_EX)
                    run(&)
                ensure
                    unlocked
                end
            end

            # The lock let go of before its file is closed: closing alone
            # would leave it to a process forked meanwhile until that one
            # has closed its copy. None in the child, whose copy #forked!
            # closed.
            def unlocked
                @lock&.flock(File::LOCK_UN)
                @lock = nil
            end

            # The lock file made with the document's access (Disk.given),
            # so that whoever the document is shared with locks it too,
            # and its owner always; 0600 where there is no document. One
            # another process made meanwhile is left as it is.
            def lock_made(path)
                old = File.exist?(@path) ? File.stat(@path) : nil
                flags = File::RDWR | File::CREAT | File::EXCL
                File.open(path, flags, 0o600) do |lock|
                    Disk.given(lock, old, least: 0o600)
                end
            rescue Errno::EEXIST
                nil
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
            def settle(before)
                doc = dying? && !@dying ? nil : @doc
                @doc = nil
                Disk.write(@path, doc) unless doc.nil? || doc == before
                @kept = !doc.nil?
            end
        end
    end
end
