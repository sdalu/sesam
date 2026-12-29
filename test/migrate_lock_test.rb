# frozen_string_literal: true

require "test_helper"

# Sesam.migrate on PostgreSQL and MySQL is held under sesam's own
# advisory lock, let go after all, the version read before it read
# again under it: another process may have migrated meanwhile. Seen in
# the SQL a mock is sent, no server running here: the database is one
# step behind when first read, and at the newest version, or past it,
# once locked. At the newest from the start, it is not locked.
class MigrateLockTest < Minitest::Test
    # Written out: two releases of sesam under two ids would not wait
    # for each other.
    ID = 495_623_299_437
    LOCKS = {
        postgres: ["SELECT pg_advisory_lock(#{ID}) LIMIT 1",
                   "SELECT pg_advisory_unlock(#{ID}) LIMIT 1"],
        mysql: ["SELECT GET_LOCK('#{ID}', 1073741823) LIMIT 1",
                "SELECT RELEASE_LOCK('#{ID}') LIMIT 1"]
    }.freeze

    LOCKS.each do |host, locks|
        define_method(:"test_on_#{host}_all_is_under_the_lock") do
            db = mock(host, Sesam::Schema.latest)
            Sesam.migrate(db)
            assert_held(locks, db.sqls)
        end

        define_method(:"test_on_#{host}_none_is_taken_with_no_step") do
            db = mock(host, Sesam::Schema.latest, Sesam::Schema.latest)
            Sesam.migrate(db)
            assert_empty db.sqls.grep(/LOCK/i)
        end

        define_method(:"test_on_#{host}_a_refusal_lets_the_lock_go") do
            db = mock(host, Sesam::Schema.latest + 1)
            assert_raises(Sesam::TooNew) { Sesam.migrate(db) }
            assert_held(locks, db.sqls)
        end
    end

    def test_a_database_with_no_such_lock_is_refused
        db = Sequel.mock
        error = assert_raises(Sesam::Error) { Sesam.migrate(db) }
        assert_match(/no lock known/, error.message)
        assert_empty db.sqls.grep_v(/\ASELECT/)
    end

    private

    # Before the lock, the version alone read (and what Sequel asks of
    # the server, its own version on MySQL); the lock let go last; and
    # between, the version read again, no user looked at for a step
    # done meanwhile.
    def assert_held(locks, sent)
        sqls = sent.grep_v(/version\(\)/i)
        early, held = sqls.slice_before(locks.first).to_a
        assert_empty early.grep_v(/sesam_schema/), "before the lock"
        assert_equal locks, [held&.first, held&.last]
        refute_empty held.grep(/SELECT.*version/), "not read again"
        assert_empty held.grep(/users/), "a step done was taken for one to do"
    end

    # A database whose tables are at `version` once its lock, always
    # given, is held, and at `first` before.
    def mock(host, version, first = Sesam::Schema.latest - 1)
        held = false
        answers = lambda do |sql|
            held ||= sql.match?(/advisory_lock|GET_LOCK/)
            next { v: "8.0.36" } if sql.match?(/version\(\)/i)
            next { v: 1 } if sql.match?(/LOCK|count\(/i)
            { version: held ? version : first }
        end
        Sequel.mock(host:, fetch: answers, columns: [:version])
              .tap(&:sqls)
    end
end
