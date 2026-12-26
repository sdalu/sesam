# frozen_string_literal: true

require "test_helper"

# Migration 7: a table of TOTP enrolments, empty, its steps used once
# on a database as in a file; going back drops it.
class TotpsMigrationTest < Minitest::Test
    def setup
        @db = Sequel.sqlite
        Sequel::Migrator.run(@db, Sesam::Schema::DIRECTORY,
                             target: 6, table: Sesam::Schema::TABLE)
        @db[:users].insert(name: "alice", created_at: 0, sessions_since: 0)
        Sesam.migrate(@db)
    end

    def test_an_enrolment_is_kept_and_its_steps_used_once
        totps = Sesam::Totps.new(Sesam::SequelStore.new(@db))
        enrolled = totps.enrol("alice", "sealed")
        assert totps.spend!(enrolled, 3)
        refute totps.spend!(enrolled, 3)
        assert_equal 1, totps.remove("alice")
    end

    def test_going_back_drops_the_table
        Sequel::Migrator.run(@db, Sesam::Schema::DIRECTORY,
                             target: 6, table: Sesam::Schema::TABLE)
        refute @db.table_exists?(:totps)
    end
end
