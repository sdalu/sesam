# frozen_string_literal: true

require "sequel"

require "sesam/store"

module Sesam
    # sesam's tables in the application's Sequel database, migrated by
    # Sesam.migrate: the store a host on Sequel gives (`#db` returns its
    # database, for a hook writing in the same transaction). A
    # transaction opened inside another joins it, as Sequel's do.
    class SequelStore
        # How a transaction of the store's begins, by the database's
        # type; elsewhere as Sequel begins it.
        # On SQLite it takes the write lock at once: one taking it only
        # at its first write fails to upgrade while another holds it,
        # where it should have waited (two adding a name at once).
        # On MySQL it reads what is committed, as PostgreSQL's do. At
        # MySQL's own level a delete that finds no row locks the gap it
        # looked in, and two inserting there after wait for each other (a
        # deadlock: two users invited at once); and a row another
        # transaction changed since is an error to MariaDB, not a row to
        # read again. What must hold is locked by its row, or by a key.
        BEGINNING = { sqlite: { mode: :immediate },
                      mysql: { isolation: :committed } }.freeze
        private_constant :BEGINNING

        # The tables whose rows the store numbers (`insert` returns it).
        NUMBERED = %i[user_keys invites].freeze

        attr_reader :db

        def initialize(db)
            unless db.is_a?(::Sequel::Database)
                raise Error, "SequelStore: a Sequel database, not " \
                             "#{db.class}"
            end
            @db = db
            @begin = BEGINNING.fetch(db.database_type, {})
            # The weakest lock that makes another writer of the row wait:
            # PostgreSQL's FOR NO KEY UPDATE leaves a row referencing it
            # (a key, a passkey of the user's) free to be inserted.
            @lock = db.database_type == :postgres ? :no_key_update : :update
            @undone = ObjectSpace::WeakMap.new
        end

        # A nil sorts first, whichever database orders it.
        def all(table, order: [], **equal)
            rows(table, equal)
                .order(*order.map { ::Sequel.asc(it, nulls: :first) }).all
        end

        def first(table, **equal) = rows(table, equal).first
        def count(table, **equal) = rows(table, equal).count

        # FOR NO KEY UPDATE on PostgreSQL, FOR UPDATE elsewhere, which
        # Sequel leaves out on SQLite: a transaction there holds the
        # write lock from its start (#initialize).
        def locked(table, **equal) = rows(table, equal).lock_style(@lock).first

        def insert(table, row)
            id = keyed(table) { rows(table, {}).insert(row) }
            NUMBERED.include?(table) ? id : nil
        end

        # A plain INSERT on every database, whose unique violation alone
        # answers false: any other error raises (a NOT NULL, a value too
        # long), where INSERT IGNORE (MySQL) would store a value cut or
        # defaulted. In a transaction, inside a savepoint, so that the
        # violation, undone with it, leaves the transaction going on
        # (PostgreSQL aborts the whole of it otherwise). Outside one, the
        # statement alone, as any other write: a transaction would be
        # dropped, and true answered, in a thread being killed.
        def claim(table, row)
            if in_transaction?
                @db.transaction(savepoint: true) { insert(table, row) }
            else
                insert(table, row)
            end
            true
        rescue Conflict
            false
        end

        def update(table, changes, **equal)
            keyed(table) { rows(table, equal).update(changes) }
        end

        def delete(table, **equal) = rows(table, equal).delete

        def delete_before(table, column, bound)
            rows(table, {}).where(::Sequel[column] < bound).delete
        end

        # An ArgumentError the block raises (a caller's refusal, sesam's or
        # the application's) rolls back and reaches the caller as itself:
        # Sequel's sqlite adapter counts ArgumentError among the driver's
        # errors and would wrap it as a Sequel::DatabaseError. One the
        # driver raises opening or ending the transaction, outside the
        # block, stays wrapped, as does every other database error, and
        # one a transaction or savepoint of the application's own Sequel
        # wrapped as it passed, around this one or inside the block. nil
        # where the outermost transaction keeps nothing, however its block
        # ended: a rollback! swallowed inside (#rollback!), told as the
        # block ends, and one the application marked itself (Sequel's
        # rollback_on_exit), told once the outermost has.
        def transaction(&)
            raised = []
            undone = nil
            value = @db.transaction(**@begin) do
                undone = @db.rollback_checker
                inside(raised, &)
            end
            value unless @undone.key?(undone) || undone&.call
        rescue ::Sequel::DatabaseError => e
            refusal!(e, raised.first)
            raise
        end

        def in_transaction? = @db.in_transaction?

        # Sequel's own: run once the outermost transaction commits,
        # dropped on its rollback; at once outside one. One registered
        # inside a savepoint goes with it, dropped where the savepoint
        # alone rolls back (a claim's refused insert, an application's
        # own savepoint).
        def after_commit(&) = @db.after_commit(savepoint: true, &)

        # Sequel's own: run where the transaction or the savepoint it is
        # registered in rolls back; nothing outside one.
        def after_rollback(&) = @db.after_rollback(savepoint: true, &)

        # The outermost transaction, the store's or the application's
        # own, marked to roll back however it ends, then left by
        # Sequel's Rollback, which it catches and answers nil for. A
        # savepoint of the application's catches it first, and what
        # follows it runs: the mark undoes that too, and the store's
        # transactions still to end answer nil, known by the one
        # rollback_checker Sequel gives each outermost transaction.
        def rollback!
            raise Error, "rollback! outside a transaction" unless
                in_transaction?
            @db.rollback_on_exit
            @undone[@db.rollback_checker] = true
            raise ::Sequel::Rollback
        end

        private

        # A transaction's block, run inside Sequel's: an ArgumentError it
        # raises kept in `raised`, which tells it from one of the
        # driver's (#refusal!).
        def inside(raised)
            yield
        rescue ArgumentError => e
            raised << e
            raise
        end

        # The ArgumentError `raised` by a transaction's block, raised as
        # itself where `error` is Sequel's wrapping of it; nothing else.
        def refusal!(error, raised)
            return unless raised && error.cause.equal?(raised)
            raise raised, cause: nil
        end

        # A unique index refusing the write, as the store's Conflict.
        def keyed(table)
            yield
        rescue ::Sequel::UniqueConstraintViolation
            raise Conflict, "#{table}: a key is taken"
        end

        # Of the primary (the :default server), whatever `servers:` the
        # database was made with: Sequel sends a read to a replica, which
        # may lag, where a password changed, a session ended or a key
        # withdrawn would still pass, and which never holds what a
        # transaction has written and not committed.
        def rows(table, equal)
            raise Error, "no table #{table.inspect} in a store" unless
                Store::TABLES.include?(table)
            @db[table].server(:default).where(equal)
        end
    end
end
