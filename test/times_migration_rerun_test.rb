# frozen_string_literal: true

require "test_helper"

# Migration 3 run again after one stopped part way (a database whose
# DDL no transaction undoes keeps what was done): a table converted
# already is left as it is, and a column whose old one was dropped
# before its new one was renamed is renamed; the run completes, every
# moment converted once.
class TimesMigrationRerunTest < Minitest::Test
    T = Time.new(2026, 11, 15, 9, 0)
    MS = Sesam::Stamp.ms(T)

    def test_a_run_stopped_after_one_table_completes_on_the_next
        db = stopped_after_users
        Sequel::Migrator.run(db, Sesam::Schema::DIRECTORY,
                             target: 9, table: Sesam::Schema::TABLE)
        assert_equal [[MS, MS]],
                     db[:users].select_map(%i[sessions_since created_at]),
                     "a table converted already was converted again"
        assert_equal [MS], db[:user_keys].select_map(:created_at),
                     "a column dropped before its rename was not renamed"
        assert_equal 9, Sesam::Schema.version(db)
    end

    private

    # Version 2 holding alice and her key, users converted as migration
    # 3 converts it, and user_keys stopped between dropping its old
    # column and renaming the new one.
    def stopped_after_users
        db = Sequel.sqlite
        Sequel::Migrator.run(db, Sesam::Schema::DIRECTORY,
                             target: 2, table: Sesam::Schema::TABLE)
        db[:users].insert(name: "alice", created_at: T, sessions_since: T)
        db[:user_keys].insert(user: "alice", digest: "d", created_at: T)
        converted(db, :users, %i[created_at sessions_since])
        db.alter_table(:user_keys) { add_column :created_at_ms, :Bignum }
        db[:user_keys].update(created_at_ms: MS)
        db.alter_table(:user_keys) { drop_column :created_at }
        db
    end

    def converted(db, table, columns)
        db.alter_table(table) do
            columns.each { add_column :"#{it}_ms", :Bignum }
        end
        db[table].update(columns.to_h { [:"#{it}_ms", MS] })
        db.alter_table(table) do
            columns.each do |column|
                drop_column column
                rename_column :"#{column}_ms", column
            end
        end
    end
end
