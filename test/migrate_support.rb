# frozen_string_literal: true

require "test_helper"

# A database part way through sesam's migrations, and what it holds,
# for the tests of Sesam.migrate itself.
module MigrateSupport
    # `db` (SQLite in memory unless given) with sesam's tables at
    # `version`, as an older sesam left them.
    def at(version, db = Sequel.sqlite)
        Sequel::Migrator.run(db, Sesam::Schema::DIRECTORY,
                             target: version, table: Sesam::Schema::TABLE)
        db
    end

    # Everything `db` holds: its DDL, and each table's rows.
    def held(db)
        ddl = db[:sqlite_master].order(:type, :name).select_map(%i[name sql])
        [ddl, db.tables.sort.to_h { [it, db[it].all] }]
    end

    def foreign_keys(db) = db.fetch("PRAGMA foreign_keys").single_value!

    # `db` running `hook` once, just before its first statement `sql`
    # matches.
    def before(db, sql, &hook)
        db.define_singleton_method(:log_connection_yield) do |text, *a, &run|
            if hook && sql.match?(text)
                once = hook
                hook = nil
                once.call
            end
            super(text, *a, &run)
        end
        db
    end
end
