# frozen_string_literal: true

require "test_helper"

# Migration 4: a passkey's label may be missing, and those sesam had
# called "unnamed" hold none; one its owner named keeps its name, and
# going back gives the word again.
class LabelMigrationTest < Minitest::Test
    def setup
        @db = Sequel.sqlite
        Sequel::Migrator.run(@db, Sesam::Schema::DIRECTORY,
                             target: 3, table: Sesam::Schema::TABLE)
        @db[:users].insert(name: "alice", created_at: 0, sessions_since: 0)
        { "p1" => "unnamed", "p2" => "phone" }.each do |id, label|
            @db[:passkeys].insert(id:, user: "alice", public_key: "pk",
                                  label:, created_at: 0)
        end
        Sesam.migrate(@db)
    end

    def test_unnamed_becomes_no_label
        assert_equal [nil, "phone"], labels
        @db[:passkeys].insert(id: "p3", user: "alice", public_key: "pk",
                              label: nil, created_at: 0)
        assert_equal [nil, "phone", nil], labels
    end

    def test_going_back_names_them_again
        Sequel::Migrator.run(@db, Sesam::Schema::DIRECTORY,
                             target: 3, table: Sesam::Schema::TABLE)
        assert_equal %w[unnamed phone], labels
    end

    private

    def labels = @db[:passkeys].order(:id).select_map(:label)
end
