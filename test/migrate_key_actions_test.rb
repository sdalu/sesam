# frozen_string_literal: true

require "key_actions_tables"
require "migrate_support"

# An application's rows naming an invitation a migration deletes (steps
# 9 and 14), on SQLite, whose foreign keys are off meanwhile: each goes,
# or is changed, as SQLite would have done with them on, where the
# application has them on, and stays untouched where it has them off.
class MigrateKeyActionsTest < Minitest::Test
    include MigrateSupport

    # Moments kept as times, one invitation a user not held yet, and the
    # last before the open ones are withdrawn.
    VERSIONS = [1, 8, 13].freeze

    KeyActionsTables::ALL.each do |name, sql|
        VERSIONS.each do |version|
            define_method(:"test_#{name}_from_#{version}") do
                assert_as_sqlite(version, sql)
            end
        end
    end

    # A user's invitations made one by step 9: two of alice's go there.
    def test_each_of_a_user_s_several_takes_its_own
        db = invited(8)
        3.upto(4) { invitation(db, "alice", id: it, used: true) }
        made(db, KeyActionsTables::CASCADE)
        Sesam.migrate(db)
        assert_equal [2], db[:replies].select_map(:greet)
    end

    # Left to the check: nothing is changed.
    ["RESTRICT", "NO ACTION"].product(VERSIONS).each do |action, version|
        define_method(:"test_#{action}_stops_it_from_#{version}") do
            db = invited(version, KeyActionsTables.keeping(action))
            was = [held(db), foreign_keys(db)]
            error = assert_raises(Sesam::Error) { Sesam.migrate(db) }
            assert_match(/greets to invites/, error.message)
            assert_equal was, [held(db), foreign_keys(db)]
        end
    end

    # A cycle is deleted with triggers firing inside themselves, which
    # SQLite's own cascade does not make an application's do: this one
    # would go on from note 4 to 5, which quotes it.
    def test_a_trigger_beside_a_cycle_stops_it
        db = invited(13, KeyActionsTables::CYCLES)
        db.run("CREATE TRIGGER mine AFTER DELETE ON notes BEGIN " \
               "DELETE FROM notes WHERE id = OLD.id + 1; END")
        was = held(db)
        error = assert_raises(Sesam::Error) { Sesam.migrate(db) }
        assert_match(/trigger.*mine/, error.message)
        assert_equal was, held(db)
        assert_nothing_left(db)
    end

    def test_with_foreign_keys_off_the_application_s_rows_are_untouched
        VERSIONS.each do |version|
            db = invited(version, KeyActionsTables::CASCADE)
            db.run("PRAGMA foreign_keys = 0")
            Sesam.migrate(db)
            assert_equal [2, 0], [db[:invites].get(:id), foreign_keys(db)]
            assert_equal [1, 2], db[:replies].select_order_map(:greet)
        end
    end

    private

    # The application's tables (`sql`) end, migrated from `version`, as
    # they do where the invitation is deleted with foreign keys on; and
    # nothing of the migration's own is left on the connection.
    def assert_as_sqlite(version, sql)
        db, other = Array.new(2) { invited(version, sql) }
        before = theirs(db)
        other[:invites].where(id: 1).delete
        Sesam.migrate(db)
        refute_equal before, theirs(other), "nothing names the invitation"
        assert_equal theirs(other), theirs(db)
        assert_nothing_left(db)
    end

    def assert_nothing_left(db)
        assert_equal 0, db.fetch("PRAGMA recursive_triggers").single_value!
        assert_equal 0, db[:sqlite_temp_master].count
    end

    # The rows of the application's tables.
    def theirs(db)
        (db.tables - Sesam::Store::TABLES - [Sesam::Schema::TABLE])
            .sort.to_h { [it, db[it].all] }
    end

    # A database at `version` with alice's invitation open and bob's
    # spent, and what `sql` makes in it, its foreign keys on.
    def invited(version, sql = "")
        db = at(version)
        %w[alice bob].each.with_index(1) do |name, id|
            row(db, :users, name:, name_key: name, created_at: Time.now)
            invitation(db, name, id:, used: name == "bob")
        end
        made(db, sql)
        db
    end

    # Rows of a cycle naming one not there yet as they are written.
    def made(db, sql)
        db.run("PRAGMA foreign_keys = 0")
        db.synchronize { it.execute_batch(sql) }
        db.run("PRAGMA foreign_keys = 1")
    end

    def invitation(db, user, id:, used:)
        now = Time.now
        row(db, :invites, id:, user:, digest: "#{user}#{id}", created_at: now,
                          expires_at: now + 86_400, used_at: (now if used))
    end

    # What of `given` the version's `table` has a column for, a moment
    # as that column holds one.
    def row(db, table, **given)
        types = db.schema(table).to_h { |name, info| [name, info[:type]] }
        db[table].insert(given.slice(*types.keys).to_h do |name, value|
            stamped = value.is_a?(Time) && types[name] == :integer
            [name, stamped ? Sesam::Stamp.ms(value) : value]
        end)
    end
end
