# frozen_string_literal: true

require "json"
require "tmpdir"

require "test_helper"

# Migration 14, and the JSON store's format 9: every open invitation
# kept before, not marked as recovery's, is withdrawn, since one that
# recovery issued before migration 11 reads as an administrator's; an
# administrator issues it again. A recovery link and an invitation
# spent stay. Going back changes nothing.
class InvitesWithdrawnMigrationTest < Minitest::Test
    FAR = 4_102_444_800_000

    # alice's open, an administrator's by its column; bruno's open, a
    # recovery link; carol's spent.
    ROWS = [
        { user: "alice", digest: "a", created_at: 5, expires_at: FAR,
          used_at: nil, recovery: false },
        { user: "bruno", digest: "b", created_at: 5, expires_at: FAR,
          used_at: nil, recovery: true },
        { user: "carol", digest: "c", created_at: 5, expires_at: FAR,
          used_at: 6, recovery: false }
    ].freeze

    def setup
        @db = Sequel.sqlite
        migrate(13)
        ROWS.each do |row|
            name = row[:user]
            @db[:users].insert(name:, name_key: name, created_at: 5,
                               sessions_gen: "S" * 16, given_gen: "G" * 16,
                               ways_gen: "W" * 16)
            @db[:invites].insert(row)
        end
        Sesam.migrate(@db)
    end

    def migrate(target)
        Sequel::Migrator.run(@db, Sesam::Schema::DIRECTORY,
                             target:, table: Sesam::Schema::TABLE)
    end

    def test_an_open_administrator_s_invitation_is_withdrawn
        assert_equal %w[b c], @db[:invites].order(:digest).select_map(:digest),
                     "an open invitation kept before was left, or more gone"
    end

    def test_going_back_changes_nothing
        migrate(13)
        assert_equal %w[b c], @db[:invites].order(:digest).select_map(:digest)
    end

    def test_a_json_document_of_format_8_withdraws_them_too
        Dir.mktmpdir do |dir|
            path = File.join(dir, "store.json")
            old = Sesam::JsonStore::Disk.empty.merge(sesam: 8)
            old[:invites] = ROWS.map.with_index(1) { |row, id| { id:, **row } }
            File.write(path, JSON.generate(old))
            assert_equal %w[b c], digests(Sesam::JsonStore.new(path)),
                         "an open invitation kept before was left, or more gone"
        end
    end

    private

    def digests(store) = store.all(:invites).map { it[:digest] }.sort
end
