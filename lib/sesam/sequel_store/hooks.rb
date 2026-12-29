# frozen_string_literal: true

require "sesam/store/waiting"

module Sesam
    class SequelStore
        # What waits for a transaction's end. Sequel knows which of them
        # run (a savepoint's dropped with it); this store runs them, once
        # the outermost transaction, one of its own, has ended and given
        # its connection back: each though another raises, and free to
        # wait for a thread that needs a connection. In a transaction the
        # application opened on its own Sequel there is no such moment:
        # Sequel runs them, the connection held, none after one raising.
        module Hooks
            # Run once the outermost transaction commits, dropped on its
            # rollback; at once outside one. One registered inside a
            # savepoint goes with it, dropped where the savepoint alone
            # rolls back (a claim's refused insert, an application's own
            # savepoint).
            def after_commit(&block)
                waiting = waited or
                    return @db.after_commit(savepoint: true, &block)
                @db.after_commit(savepoint: true) { waiting.push(block) }
            end

            # Run where the transaction or the savepoint it is registered
            # in rolls back, a savepoint's as it does; nothing outside
            # one.
            def after_rollback(&block)
                waiting = waited or
                    return @db.after_rollback(savepoint: true, &block)
                @db.after_rollback(savepoint: true) do
                    next waiting.now(block) if in_transaction?
                    waiting.push(block)
                end
            end

            private

            # What waits for the end of the transaction open, nil where
            # the outermost is not the store's own.
            def waited
                @waiting[@db.rollback_checker] if in_transaction?
            end

            # The block, given what waits for its end: an outermost
            # transaction of the store's (#waited_by), and then that run.
            def ending
                waiting = Store::Waiting.new
                yield waiting
            ensure
                waiting.run
            end

            # The transaction open, by what Sequel gives each outermost
            # one (its rollback_checker), what waits for its end known by
            # it where given.
            def waited_by(waiting)
                @db.rollback_checker.tap { @waiting[it] = waiting if waiting }
            end
        end
        private_constant :Hooks
    end
end
