# frozen_string_literal: true

require "minitest/mock"

require "migrate_support"

# Sesam.migrate and SQLite's foreign keys: off while it makes tables
# anew, so that no row of an application's goes with a table dropped,
# checked before it is kept, and set back as they were.
class MigrateForeignKeysTest < Minitest::Test
    include MigrateSupport

    def test_an_application_s_rows_stay_through_a_table_made_anew
        db = with_profile(at(2))
        Sesam.migrate(db)
        assert_equal [%w[alice Alice]], db[:profiles].select_map(%i[user as])
        db[:users].delete
        assert_equal 0, db[:profiles].count, "the cascade is gone"
    end

    def test_foreign_keys_off_stay_off
        db = Sequel.sqlite(foreign_keys: false)
        Sesam.migrate(db)
        assert_equal 0, foreign_keys(db)
    end

    def test_foreign_keys_on_are_on_after
        db = Sequel.sqlite
        Sesam.migrate(db)
        assert_equal 1, foreign_keys(db)
    end

    # A step leaving an application's row naming a user it took.
    def test_a_row_left_naming_none_is_refused_nothing_kept
        db = with_profile(at(2))
        held = held(db)
        taking = ->(*, **) { db[:users].delete }
        error = Sequel::Migrator.stub(:run, taking) do
            assert_raises(Sesam::Error) { Sesam.migrate(db) }
        end
        assert_match(/profiles to users/, error.message)
        assert_equal [held, 1], [held(db), foreign_keys(db)]
    end

    # Rows naming none already, the application's and one of sesam's
    # whose table is made anew, its rows numbered anew.
    def test_a_row_naming_none_before_does_not_block
        db = with_profile(at(2))
        orphaned(db)
        Sesam.migrate(db)
        assert_equal Sesam::Schema.latest, Sesam::Schema.version(db)
        assert_equal %w[alice ghost], db[:profiles].select_order_map(:user)
    end

    private

    def with_profile(db)
        db.create_table(:profiles) do
            foreign_key :user, :users, type: String, on_delete: :cascade
            String :as
        end
        db[:users].insert(name: "alice", created_at: Time.now)
        db[:profiles].insert(user: "alice", as: "Alice")
        db
    end

    # The first passkey of two deleted leaves a gap in their numbers.
    def orphaned(db)
        db.run("PRAGMA foreign_keys = 0")
        db[:profiles].insert(user: "ghost")
        %w[p1 p2].each do |id|
            db[:passkeys].insert(id:, user: "ghost", public_key: "pk",
                                 label: "phone", created_at: Time.now)
        end
        db[:passkeys].where(id: "p1").delete
        db.run("PRAGMA foreign_keys = 1")
    end
end
