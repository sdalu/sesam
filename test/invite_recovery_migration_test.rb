# frozen_string_literal: true

require "json"
require "tmpdir"

require "test_helper"

# Migration 11, and the JSON store's format 8: an invitation says
# whether recovery issued it (`recovery`), those issued before by an
# administrator, as none said otherwise. Going back drops it. Run to 11
# alone, and a JSON invitation spent: migration 14 and format 9
# withdraw an open one.
class InviteRecoveryMigrationTest < Minitest::Test
    FAR = 4_102_444_800_000

    def setup
        @db = Sequel.sqlite
        migrate(10)
        @db[:users].insert(name: "alice", name_key: "alice", created_at: 5,
                           sessions_gen: "S" * 16, given_gen: "G" * 16,
                           ways_gen: "W" * 16)
        @db[:invites].insert(user: "alice", digest: "d", created_at: 5,
                             expires_at: FAR)
        migrate(11)
    end

    def migrate(target)
        Sequel::Migrator.run(@db, Sesam::Schema::DIRECTORY,
                             target:, table: Sesam::Schema::TABLE)
    end

    def test_an_invitation_kept_before_is_an_administrator_s
        assert_equal [false], @db[:invites].select_map(:recovery)
    end

    def test_going_back_drops_it
        migrate(10)
        refute_includes @db[:invites].columns, :recovery
    end

    def test_a_json_document_of_format_7_gains_it
        Dir.mktmpdir do |dir|
            path = File.join(dir, "store.json")
            old = Sesam::JsonStore::Disk.empty.merge(sesam: 7)
            old[:invites] = [{ id: 1, user: "b", digest: "d", created_at: 0,
                               expires_at: FAR, used_at: 1 }]
            File.write(path, JSON.generate(old))
            row = Sesam::JsonStore.new(path).first(:invites, user: "b")
            assert_equal false, row[:recovery]
        end
    end
end
