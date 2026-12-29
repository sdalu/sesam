# frozen_string_literal: true

require "test_helper"

# Sesam.migrate on PostgreSQL and MySQL is held under sesam's own
# advisory lock, taken before anything is read and let go after all.
# Seen in the SQL a mock is sent, no server running here: the database
# is at the newest version already, or past it.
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
        assert_empty db.sqls
    end

    private

    # The lock's statements first and last, the version read between;
    # what Sequel asks of the server (its own version, on MySQL) to
    # write the first aside.
    def assert_held(locks, sent)
        sqls = sent.grep_v(/version\(\)/i)
        assert_equal locks, [sqls.first, sqls.last]
        assert(sqls[1...-1].any? { it.include?("sesam_schema") })
    end

    # A database whose tables are at `version`, every lock given.
    def mock(host, version)
        answers = lambda do |sql|
            next { v: "8.0.36" } if sql.match?(/version\(\)/i)
            next { v: 1 } if sql.match?(/LOCK|count\(/i)
            { version: }
        end
        Sequel.mock(host:, fetch: answers, columns: [:version])
              .tap(&:sqls)
    end
end
