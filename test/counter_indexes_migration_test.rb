# frozen_string_literal: true

require "test_helper"

# Migration 8: a passkey's counter holds any unsigned 32-bit value
# (WebAuthn's signCount), and a user's keys, invitations and passkeys
# are found by an index on `user`, not a scan; going back undoes both.
class CounterIndexesMigrationTest < Minitest::Test
    OWNED = %i[user_keys invites passkeys].freeze

    def setup
        @db = Sequel.sqlite
        Sequel::Migrator.run(@db, Sesam::Schema::DIRECTORY,
                             target: 7, table: Sesam::Schema::TABLE)
        @db[:users].insert(name: "alice", created_at: 0, sessions_since: 0,
                           given_since: 0)
        @db[:passkeys].insert(id: "c1", user: "alice", public_key: "pk",
                              sign_count: 7, created_at: 0)
        Sesam.migrate(@db)
    end

    def test_the_counter_is_a_bignum_its_value_kept
        assert_equal "bigint", type_of(:sign_count), "the counter is narrow"
        assert_equal [7], @db[:passkeys].select_map(:sign_count)
        @db[:passkeys].update(sign_count: 0xFFFF_FFFF)
        assert_equal [0xFFFF_FFFF], @db[:passkeys].select_map(:sign_count)
    end

    def test_each_owned_table_has_an_index_on_user
        OWNED.each do |table|
            assert user_index?(table), "#{table} has no index on user"
        end
    end

    def test_going_back_undoes_both
        Sequel::Migrator.run(@db, Sesam::Schema::DIRECTORY,
                             target: 7, table: Sesam::Schema::TABLE)
        assert_equal "integer", type_of(:sign_count)
        OWNED.each { refute user_index?(it), "#{it} keeps its index" }
    end

    # A table an application made with its own index on `user` gets no
    # second, and keeps its own going back. Up to 8 only: 9 adds a key
    # on an invitation's user, which is not this index.
    def test_an_index_there_before_is_left_alone
        db = Sequel.sqlite
        Sequel::Migrator.run(db, Sesam::Schema::DIRECTORY,
                             target: 7, table: Sesam::Schema::TABLE)
        db.add_index(:invites, :user, name: :own_invites_user)
        Sequel::Migrator.run(db, Sesam::Schema::DIRECTORY,
                             target: 8, table: Sesam::Schema::TABLE)
        assert_equal [:own_invites_user], indexes_on_user(db, :invites)
        Sequel::Migrator.run(db, Sesam::Schema::DIRECTORY,
                             target: 7, table: Sesam::Schema::TABLE)
        assert_equal [:own_invites_user], indexes_on_user(db, :invites)
    end

    private

    def type_of(column)
        @db.schema(:passkeys).to_h.dig(column, :db_type).downcase
    end

    def user_index?(table) = !indexes_on_user(@db, table).empty?

    def indexes_on_user(db, table)
        db.indexes(table).select { |_, index| index[:columns] == [:user] }
          .keys
    end
end
