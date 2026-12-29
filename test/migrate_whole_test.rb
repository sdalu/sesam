# frozen_string_literal: true

require "migrate_support"

# Sesam.migrate on SQLite is kept whole or not at all: what it refuses
# it refuses before any step, and an error part way leaves the database
# as it was, its foreign keys as they were set.
class MigrateWholeTest < Minitest::Test
    include MigrateSupport

    def test_doubled_names_leave_an_older_database_as_it_was
        db = at(4)
        %w[bob Bob].each { db[:users].insert(name: it, created_at: 0) }
        assert_untouched(db, Sesam::Error, /case alone: Bob, bob/)
    end

    # U+212A KELVIN SIGN, which downcases to k.
    def test_a_misnamed_user_leaves_an_older_database_as_it_was
        db = at(8)
        db[:users].insert(name: "\u{212A}ate", created_at: 0,
                          sessions_since: 0)
        db[:invites].insert(user: "\u{212A}ate", digest: "d", created_at: 0,
                            expires_at: 4_102_444_800_000)
        assert_untouched(db, Sesam::Error, /no user's name/)
    end

    # The last step's, every other done by then.
    def test_an_error_part_way_leaves_the_database_as_it_was
        db = at(2)
        db[:users].insert(name: "alice", created_at: Time.now)
        before(db, /SET `version` = 15/) { raise IOError, "disk gone" }
        assert_untouched(db, IOError, /disk gone/)
    end

    def test_it_is_refused_inside_a_transaction
        db = at(2)
        held = held(db)
        error = assert_raises(Sesam::Error) do
            db.transaction { Sesam.migrate(db) }
        end
        assert_match(/inside a caller's transaction/, error.message)
        assert_equal held, held(db)
    end

    def test_a_sharded_database_is_refused
        db = Sequel.sqlite(servers: { other: {} })
        error = assert_raises(Sesam::Error) { Sesam.migrate(db) }
        assert_match(/sharded/, error.message)
        assert_empty db.tables
    end

    private

    def assert_untouched(db, error, message)
        was = [held(db), foreign_keys(db)]
        assert_match message,
                     assert_raises(error) { Sesam.migrate(db) }.message
        assert_equal was, [held(db), foreign_keys(db)]
    end
end
