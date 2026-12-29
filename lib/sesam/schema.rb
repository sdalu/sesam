# frozen_string_literal: true

require "sequel"

module Sesam
    # sesam's tables in the application's database, migrated by
    # Sesam.migrate with a version of their own (`sesam_schema`), apart
    # from the application's migrations: the application runs this one
    # first, its own tables (a profile keyed by the user) pointing at
    # sesam's.
    module Schema
        ::Sequel.extension :migration

        DIRECTORY = File.expand_path("migrations", __dir__)
        TABLE = :sesam_schema

        # The newest migration this sesam carries.
        def self.latest
            Dir.children(DIRECTORY).filter_map do |file|
                file[/\A(\d+)_\w+\.rb\z/, 1]&.to_i
            end.max
        end

        # The version `db` is at, 0 before any migration: its primary's
        # (the :default server), a read replica being possibly behind.
        def self.version(db)
            rows = db[TABLE].server(:default)
            there?(db, rows) ? rows.get(:version).to_i : 0
        end

        # Whether the table of `rows` is there, as Sequel's table_exists?
        # asks it, which would ask a replica.
        def self.there?(db, rows)
            db.transaction(savepoint: :only) do
                rows.get(::Sequel.as(nil, :there))
            end
            true
        rescue ::Sequel::DatabaseError
            false
        end
        private_class_method :there?

        # sesam's own advisory lock ("sesam" in ASCII), apart from the one
        # Sequel's migrator takes for an application's migrations.
        LOCK = 0x736573616d

        # The steps no store passes holding two names differing by case
        # alone, and holding a name no user could be given.
        DOUBLED = 9
        MISNAMED = 15
        private_constant :DOUBLED, :MISNAMED

        # Refuses a transaction of the caller's: SQLite turns no foreign
        # key off inside one, so a table made anew would take the
        # application's rows with it, and nothing here could undo a step
        # alone.
        def self.inside!(db)
            return unless db.in_transaction?
            raise Error, "Sesam.migrate inside a caller's transaction: " \
                         "run it before one"
        end

        # Refuses to migrate a database with servers (shards, a read
        # replica: Sequel tells neither from the other): the lock is one
        # connection's, and what a step reads would come from another
        # server than the one it writes.
        def self.sharded!(db)
            return unless db.sharded?
            raise Error, "Sesam.migrate: a step to do on a sharded " \
                         "database (shards or replicas, `servers:`), " \
                         "which no one lock covers: migrate through a " \
                         "connection made without servers:, to the primary"
        end

        # The block run while no other process migrates `db`.
        def self.alone(db, &)
            return Sqlite.alone(db, &) if db.database_type == :sqlite
            unless db.respond_to?(:with_advisory_lock)
                raise Error, "Sesam.migrate: no lock known for a database " \
                             "of type #{db.database_type}"
            end
            db.with_advisory_lock(LOCK, wait: true, &)
        end

        # `db` brought to this sesam's newest, what it refuses refused
        # before any step. Run under the lock (.alone), so that the
        # version read is the one the steps start from.
        def self.upgrade(db)
            current = version(db)
            if current > latest
                raise TooNew, "sesam's tables are at #{current}, this " \
                              "sesam knows up to #{latest}: update it"
            end
            names_checked!(db, current)
            ::Sequel::Migrator.run(db, DIRECTORY, target: latest, table: TABLE)
        end

        # The names steps 9 and 15 refuse, refused before the first step.
        def self.names_checked!(db, current)
            return unless current < MISNAMED && db.table_exists?(:users)
            names = db[:users].select_map(:name)
            Users.doubled!(names) if current < DOUBLED
            Users.misnamed!(names)
        end
        private_class_method :names_checked!

        # A migration on SQLite: one transaction, holding the write lock
        # from its start, so that it is kept whole or not at all.
        module Sqlite
            # The block run in it on one connection, its foreign keys off
            # meanwhile, a table made anew being dropped under the rows
            # naming it: set outside the transaction, SQLite ignoring the
            # PRAGMA inside one, and set back once it has ended.
            def self.alone(db, &)
                db.synchronize do
                    keys = db.fetch("PRAGMA foreign_keys").single_value!
                    db.run("PRAGMA foreign_keys = 0")
                    db.transaction(mode: :immediate) do
                        keys == 1 ? unbroken(db, &) : yield
                    end
                ensure
                    db.run("PRAGMA foreign_keys = #{keys}") if keys
                end
            end

            # The block's value; Error, which rolls it back, where it left
            # a row naming none that was not there before.
            def self.unbroken(db)
                before = orphans(db)
                value = yield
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
            private_class_method :unbroken, :orphans
        end
        private_constant :Sqlite
    end

    # Migrates `db`'s sesam tables to this sesam's newest; one there
    # already has its version read and nothing more, so that a start
    # with no step to do takes no lock. With one, it runs alone: another
    # process doing so is waited for (on SQLite for the connection's
    # busy timeout, then a Sequel::DatabaseError, nothing changed).
    # TooNew for a database past it, never migrated down nor read as if
    # older; Error for users whose names must change first, before any
    # step; Error too inside a transaction, or, with a step to do, on a
    # database with servers (shards, a read replica).
    # On SQLite all the steps are kept or none; elsewhere each step is,
    # or, where no transaction undoes DDL (MySQL), completed by a run
    # again.
    def self.migrate(db)
        Schema.inside!(db)
        # Read again under the lock before anything else is decided.
        return Schema.latest if Schema.version(db) == Schema.latest
        Schema.sharded!(db)
        Schema.alone(db) { Schema.upgrade(db) }
    end
end
