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

            def in_transaction? = @monitor.mon_owned? && !@doc.nil?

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

            private

            # One write of the store's own: a transaction where none is
            # open. Called by a thread being killed already, it is kept,
            # being whole, as the one statement it is on Sequel: what an
            # ensure undoes (a link whose mail was cut) is undone.
            def written(&) = joined(dying?, &)

            # The block in the transaction open, or in one of its own,
            # kept by a thread being killed where `dying`.
            def joined(dying, &)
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
                @dying = dying
                @after = []
                @rolled = []
                @kept = false
                outermost(&)
            ensure
                run = @kept ? @after : @rolled
                @after = nil
                @rolled = nil
                run.each(&:call)
            end

            def outermost(&)
                path = "#{@path}.lock"
                lock_made(path) unless File.exist?(path)
                File.open(path, File::RDWR) do |lock|
                    lock.flock(File::LOCK_EX)
                    run(&)
                end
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
