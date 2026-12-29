# frozen_string_literal: true

require "monitor"

require "sesam/schema/attached"
require "sesam/schema/key_actions"

module Sesam
    module Schema
        # A migration on SQLite: one transaction, holding the write lock
        # from its start, so that it is kept whole or not at all.
        module Sqlite
            # One thread of this process at a time: a second one would
            # wait for the write lock in SQLite's busy timeout, holding
            # Ruby's own lock, so that the thread migrating could not go
            # on. Taken before a connection is, never while holding one,
            # so that two threads sharing a pool of one do not each hold
            # what the other waits for.
            TURN = Monitor.new
            private_constant :TURN

            # The block run while no other thread or process migrates.
            def self.alone(db, &)
                TURN.synchronize { connected(db, &) }
            end

            # The block run in the transaction on one connection, its
            # foreign keys off meanwhile, a table made anew being dropped
            # under the rows naming it: set outside the transaction,
            # SQLite ignoring the PRAGMA inside one, and set back once it
            # has ended.
            def self.connected(db, &)
                db.synchronize do
                    keys = db.fetch("PRAGMA foreign_keys").single_value!
                    db.run("PRAGMA foreign_keys = 0")
                    db.transaction(mode: :immediate) { whole(db, keys, &) }
                ensure
                    db.run("PRAGMA foreign_keys = #{keys}") if keys
                end
            end

            # The run itself, in the transaction, `keys` 1 where foreign
            # keys were on.
            def self.whole(db, keys, &)
                Attached.aside(db) { keys == 1 ? unbroken(db, &) : yield }
            end

            # The block, deleting from `table`, run with what the ON
            # DELETE of the keys naming its rows does, where .alone turned
            # them off; as it is where they were off already, or are on.
            def self.deleting(db, table, &)
                return yield unless @unkeyed.equal?(db)
                KeyActions.under(db, table, &)
            end

            # The block run with `db` noted as one whose keys are off for
            # the run alone (.deleting).
            def self.unkeyed(db)
                was = @unkeyed
                @unkeyed = db
                yield
            ensure
                @unkeyed = was
            end

            # The block's value; Error, which rolls it back, where it left
            # a row naming none that was not there before.
            def self.unbroken(db, &)
                before = orphans(db)
                value = unkeyed(db, &)
                broken = orphans(db).select { |k, n| n > before.fetch(k, 0) }
                return value if broken.empty?
                raise Error, "Sesam.migrate: rows left naming none, nothing " \
                             "changed: #{broken.keys.map { it.join(" to ") }
                                              .join(", ")}"
            end

            # How many rows of each table name none of each other. Counted,
            # a table made anew numbering its rows anew.
            def self.orphans(db)
                db.fetch("PRAGMA foreign_key_check")
                  .map { it.values_at(:table, :parent) }.tally
            end
            private_class_method :connected, :whole, :unkeyed,
                                 :unbroken, :orphans
        end
    end
end
