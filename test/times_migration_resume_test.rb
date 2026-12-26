# frozen_string_literal: true

require "test_helper"

# Migration 3 run again after one stopped once it had added its new
# columns (a database without transactional DDL keeps them): the
# columns there already are not added twice, and it completes.
class TimesMigrationResumeTest < Minitest::Test
    T = Time.new(2026, 11, 15, 9, 0)

    def test_a_run_stopped_after_adding_completes_on_the_next
        db = stopped_after_adding
        Sequel::Migrator.run(db, Sesam::Schema::DIRECTORY,
                             target: 9, table: Sesam::Schema::TABLE)
        ms = Sesam::Stamp.ms(T)
        assert_equal [[ms, ms]],
                     db[:users].select_map(%i[sessions_since created_at])
        assert_equal 9, Sesam::Schema.version(db)
    end

    private

    # Version 2 holding alice, the columns migration 3 adds to users
    # there already.
    def stopped_after_adding
        db = Sequel.sqlite
        Sequel::Migrator.run(db, Sesam::Schema::DIRECTORY,
                             target: 2, table: Sesam::Schema::TABLE)
        db[:users].insert(name: "alice", created_at: T, sessions_since: T)
        db.alter_table(:users) do
            add_column :sessions_since_ms, :Bignum
            add_column :created_at_ms, :Bignum
        end
        db
    end
end
