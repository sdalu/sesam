# frozen_string_literal: true

require "test_helper"

# Migration 13: the plain index on invites.user (migration 8) is
# dropped, the unique invites_user_key (migration 9) finding a user's
# invitation already; going back makes it again. JsonStore keeps no
# indexes: its document needs nothing.
class InvitesUserIndexMigrationTest < Minitest::Test
    def setup
        @db = Sequel.sqlite
        Sesam.migrate(@db)
    end

    def test_the_unique_key_alone_indexes_an_invitation_s_user
        assert_equal [:invites_user_key], indexes_on_user,
                     "a second index on invites.user kept"
    end

    def test_going_back_makes_the_plain_index_again
        Sequel::Migrator.run(@db, Sesam::Schema::DIRECTORY,
                             target: 12, table: Sesam::Schema::TABLE)
        assert_equal %i[invites_user_index invites_user_key],
                     indexes_on_user.sort
    end

    private

    def indexes_on_user
        @db.indexes(:invites)
           .select { |_name, index| index[:columns] == [:user] }
           .keys
    end
end
