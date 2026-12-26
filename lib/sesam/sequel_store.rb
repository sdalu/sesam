# frozen_string_literal: true

require "sequel"

module Sesam
    # sesam's tables in the application's Sequel database, migrated by
    # Sesam.migrate: the store a host on Sequel gives (`#db` returns its
    # database, for a hook writing in the same transaction). A
    # transaction opened inside another joins it, as Sequel's do.
    class SequelStore
        # sesam's tables, the only ones a store reads or writes.
        TABLES = %i[users user_keys user_addresses invites passkeys
                    totps spent].freeze

        # The tables whose rows the store numbers (`insert` returns it).
        NUMBERED = %i[user_keys invites].freeze

        attr_reader :db

        def initialize(db)
            unless db.is_a?(::Sequel::Database)
                raise Error, "SequelStore: a Sequel database, not " \
                             "#{db.class}"
            end
            @db = db
            # On SQLite a transaction takes the write lock as it begins:
            # one taking it only at its first write fails to upgrade
            # while another holds it, where it should have waited (two
            # adding a name at once).
            @begin = db.database_type == :sqlite ? { mode: :immediate } : {}
        end

        # A nil sorts first, whichever database orders it.
        def all(table, order: [], **equal)
            rows(table, equal)
                .order(*order.map { ::Sequel.asc(it, nulls: :first) }).all
        end

        def first(table, **equal) = rows(table, equal).first
        def count(table, **equal) = rows(table, equal).count

        def insert(table, row)
            id = keyed(table) { rows(table, {}).insert(row) }
            NUMBERED.include?(table) ? id : nil
        end

        # INSERT ... ON CONFLICT DO NOTHING (INSERT IGNORE on MySQL), so
        # that nothing is raised: a unique violation rescued would leave
        # a PostgreSQL transaction aborted. A NOT NULL violation still
        # raises on SQLite and PostgreSQL, where INSERT OR IGNORE would
        # have skipped the row.
        def claim(table, row)
            set = rows(table, {})
            set = mysql? ? set.insert_ignore : set.insert_conflict({})
            @db.execute_dui(set.insert_sql(row)) == 1
        end

        def update(table, changes, **equal)
            keyed(table) { rows(table, equal).update(changes) }
        end

        def delete(table, **equal) = rows(table, equal).delete

        def delete_before(table, column, bound)
            rows(table, {}).where(::Sequel[column] < bound).delete
        end

        # A rollback! anywhere inside, in a joined transaction too, undoes
        # the outermost one, which answers nil: Sequel's Rollback, raised
        # through the joined blocks, is caught by Sequel's outermost.
        def transaction
            @db.transaction(**@begin) do
                yield
            rescue Rollback
                raise ::Sequel::Rollback
            end
        end

        def in_transaction? = @db.in_transaction?

        def rollback!
            raise Error, "rollback! outside a transaction" unless
                in_transaction?
            raise Rollback
        end

        private

        def mysql? = @db.database_type == :mysql

        # A unique index refusing the write, as the store's Conflict.
        def keyed(table)
            yield
        rescue ::Sequel::UniqueConstraintViolation
            raise Conflict, "#{table}: a key is taken"
        end

        def rows(table, equal)
            raise Error, "no table #{table.inspect} in a store" unless
                TABLES.include?(table)
            @db[table].where(equal)
        end
    end
end
