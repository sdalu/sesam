# frozen_string_literal: true

require "json"
require "tmpdir"

require "test_helper"

# Migration 10, and the JSON store's format 7: a user's sessions and
# what is given on their behalf end by generations alone, so the
# moments they once ended by (sessions_since, given_since) go, the
# generations kept. Going back adds them, nothing ended.
class MomentsDroppedTest < Minitest::Test
    GONE = %i[sessions_since given_since].freeze

    def setup
        @db = Sequel.sqlite
        migrate(9)
        @db[:users].insert(name: "alice", name_key: "alice", created_at: 5,
                           sessions_since: 5, given_since: 0,
                           sessions_gen: "S" * 16, given_gen: "G" * 16,
                           ways_gen: "W" * 16)
        Sesam.migrate(@db)
    end

    def migrate(target)
        Sequel::Migrator.run(@db, Sesam::Schema::DIRECTORY,
                             target:, table: Sesam::Schema::TABLE)
    end

    def test_the_moments_go_and_the_generations_stay
        assert_empty GONE & @db[:users].columns, "a moment was kept"
        assert_equal [["S" * 16, "G" * 16]],
                     @db[:users].select_map(%i[sessions_gen given_gen])
    end

    def test_going_back_adds_them_nothing_ended
        migrate(9)
        assert_equal [[0, 0]], @db[:users].select_map(GONE)
    end

    def test_a_json_document_of_format_6_loses_them
        Dir.mktmpdir do |dir|
            path = File.join(dir, "store.json")
            old = Sesam::JsonStore::Disk.empty.merge(sesam: 6)
            old[:users] = [{ name: "b", created_at: 0, sessions_since: 0,
                             given_since: 0, sessions_gen: "s" * 16 }]
            File.write(path, JSON.generate(old))
            row = Sesam::JsonStore.new(path).first(:users, name: "b")
            assert_empty GONE & row.keys, "a moment was kept"
            assert_equal "s" * 16, row[:sessions_gen]
        end
    end
end
