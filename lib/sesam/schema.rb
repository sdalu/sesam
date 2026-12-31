# frozen_string_literal: true

require "sequel"

require "sesam/sqlite_wait"
require "sesam/schema/sqlite"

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

        # The block, a step deleting rows of `table`: a row of the
        # application's naming one goes as its foreign key says (ON
        # DELETE), on SQLite too, whose keys are off while it migrates.
        def self.deleting(db, table, &)
            return yield unless db.database_type == :sqlite
            Sqlite.deleting(db, table, &)
        end

        # The block, a step having Sequel make `table` anew on SQLite,
        # which has no other way to change a column's type: what the
        # application put on it, its triggers and its indexes, is kept.
        def self.kept(db, table, &)
            return yield unless db.database_type == :sqlite
            Attached.kept(db, table, &)
        end

        # Refuses what an application's trigger would keep of `columns`, a
        # step about to drop them on SQLite (Attached.unnamed!). Another
        # database's is its own to keep or refuse.
        def self.unnamed!(db, columns)
            return if db.database_type != :sqlite || columns.empty?
            Attached.unnamed!(db, columns)
        end

        # `name` as an identifier in SQLite's SQL, whatever the
        # database's quote_identifiers says.
        def self.quoted(name) = "\"#{name.gsub("\"", "\"\"")}\""

        # Refuses the version `current` of a newer sesam's tables.
        def self.known!(current)
            return unless current > latest
            raise TooNew, "sesam's tables are at #{current}, this sesam " \
                          "knows up to #{latest}: update it"
        end

        # `db` brought to this sesam's newest, what it refuses refused
        # before any step. Run under the lock (.alone), so that the
        # version read is the one the steps start from.
        def self.upgrade(db)
            current = version(db)
            known!(current)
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
        private_constant :Sqlite
    end

    # Migrates `db`'s sesam tables to this sesam's newest; one there
    # already has its version read and nothing more, so that a start
    # with no step to do takes no lock. With one, it runs alone: another
    # process doing so is waited for (on SQLite for the connection's
    # busy timeout, then a Sequel::DatabaseError, nothing changed), as
    # another thread is (on SQLite for as long as it takes).
    # TooNew for a database past it, never migrated down nor read as if
    # older; Error for users whose names must change first, before any
    # step; Error too inside a transaction, or, with a step to do, on a
    # database with servers (shards, a read replica).
    # On SQLite all the steps are kept or none; elsewhere each step is,
    # or, where no transaction undoes DDL (MySQL), completed by a run
    # again.
    def self.migrate(db)
        Schema.inside!(db)
        SqliteWait.on(db)
        # Read again under the lock before any step is.
        current = Schema.version(db)
        return current if current == Schema.latest
        Schema.known!(current)
        Schema.sharded!(db)
        Schema.alone(db) { Schema.upgrade(db) }
    end
end
