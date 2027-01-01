# frozen_string_literal: true

require "test_helper"

# What the migrations build, column by column (name, type, null
# allowed, default) and index by index, pinned: a migration that
# changes a column's default or drops an index answers to a test,
# where the suite's other tests may run alike on either. A change
# of the schema made on purpose updates this pin in the same commit.
class SchemaPinTest < Minitest::Test
    SCHEMA = {
        invites: [[:id, :integer, false, nil], [:user, :string, false, nil],
                  [:digest, :string, false, nil],
                  [:created_at, :integer, false, nil],
                  [:expires_at, :integer, false, nil],
                  [:used_at, :integer, true, nil],
                  [:recovery, :boolean, false, false]],
        passkeys: [[:id, :string, false, nil], [:user, :string, false, nil],
                   [:public_key, :string, false, nil],
                   [:sign_count, :integer, false, 0],
                   [:label, :string, true, nil],
                   [:created_at, :integer, false, nil],
                   [:discoverable, :boolean, false, true],
                   [:used_at, :integer, true, nil]],
        sesam_schema: [[:version, :integer, false, 0]],
        spent: [[:digest, :string, false, nil],
                [:expires_at, :integer, false, nil]],
        totps: [[:user, :string, false, nil], [:secret, :string, false, nil],
                [:last_step, :integer, false, 0],
                [:created_at, :integer, false, nil], [:id, :string, true, nil]],
        user_addresses: [[:address, :string, false, nil],
                         [:user, :string, false, nil],
                         [:created_at, :integer, false, nil]],
        user_keys: [[:id, :integer, false, nil], [:user, :string, false, nil],
                    [:digest, :string, false, nil],
                    [:label, :string, true, nil],
                    [:created_at, :integer, false, nil]],
        user_sessions: [[:id, :string, false, nil],
                        [:user, :string, false, nil],
                        [:how, :string, false, nil],
                        [:given_by, :string, true, nil],
                        [:agent, :string, true, nil],
                        [:sessions_gen, :string, false, nil],
                        [:given_gen, :string, false, nil],
                        [:created_at, :integer, false, nil],
                        [:seen_at, :integer, false, nil],
                        [:expires_at, :integer, false, nil]],
        users: [[:name, :string, false, nil], [:password, :string, true, nil],
                [:created_at, :integer, false, nil],
                [:name_key, :string, true, nil],
                [:sessions_gen, :string, true, nil],
                [:given_gen, :string, true, nil],
                [:ways_gen, :string, true, nil],
                [:locked_at, :integer, true, nil]]
    }.freeze

    INDEXES = {
        invites: [[[:digest], true], [[:user], true]],
        passkeys: [[[:user], false]],
        spent: [[[:expires_at], false]],
        user_keys: [[[:digest], true], [[:user], false]],
        user_sessions: [[[:expires_at], false], [[:user], false]],
        users: [[[:name_key], true]]
    }.freeze

    def setup
        @db = Sequel.sqlite
        Sesam.migrate(@db)
    end

    def test_the_tables_are_these
        assert_equal SCHEMA.keys.sort, @db.tables.sort
    end

    def test_each_column_is_as_pinned
        SCHEMA.each do |table, columns|
            found = @db.schema(table).map do |name, column|
                [name, column[:type], column[:allow_null],
                 column[:ruby_default]]
            end
            assert_equal columns, found, "the columns of #{table}"
        end
    end

    def test_each_index_is_as_pinned
        SCHEMA.each_key do |table|
            found = @db.indexes(table).values
                       .map { [it[:columns], it[:unique]] }.sort_by(&:inspect)
            assert_equal INDEXES.fetch(table, []), found,
                         "the indexes of #{table}"
        end
    end
end
