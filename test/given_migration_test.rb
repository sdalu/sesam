# frozen_string_literal: true

require "test_helper"

# Migration 5: every user holds the moment what was given on their
# behalf was ended, 0 for the ones there before it; going back drops it.
class GivenMigrationTest < Minitest::Test
    def setup
        @db = Sequel.sqlite
        Sequel::Migrator.run(@db, Sesam::Schema::DIRECTORY,
                             target: 4, table: Sesam::Schema::TABLE)
        @db[:users].insert(name: "alice", created_at: 5, sessions_since: 5)
        Sesam.migrate(@db)
    end

    def test_a_user_there_before_has_nothing_ended
        assert_equal [0], @db[:users].select_map(:given_since)
        users = Sesam::Users.new(Sesam::SequelStore.new(@db))
        assert users.given_valid?("alice", 5)
    end

    def test_going_back_drops_the_moment
        Sequel::Migrator.run(@db, Sesam::Schema::DIRECTORY,
                             target: 4, table: Sesam::Schema::TABLE)
        refute_includes @db[:users].columns, :given_since
    end
end
