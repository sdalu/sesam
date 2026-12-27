# frozen_string_literal: true

require "test_helper"

# Migration 9: a table of spent values; each user a lower-case key of
# their name and three random generations; each TOTP enrolment an id;
# one invitation per user, of several the newest open one, else the
# newest. Going back undoes it. Run to 9 alone: migration 14 withdraws
# the open invitations this one keeps.
class KeysMigrationTest < Minitest::Test
    FAR = 4_102_444_800_000
    GEN = /\A[A-Za-z0-9_-]{16}\z/

    def setup
        @db = at_eight
        %w[alice Bob dora].each { user(@db, it) }
        invitations
        @db[:totps].insert(user: "alice", secret: "s", created_at: 0)
        Sequel::Migrator.run(@db, Sesam::Schema::DIRECTORY,
                             target: 9, table: Sesam::Schema::TABLE)
    end

    def test_each_user_has_the_lower_case_key_of_their_name
        keys = @db[:users].order(:name).select_map(%i[name name_key])
        assert_equal [%w[Bob bob], %w[alice alice], %w[dora dora]], keys
    end

    def test_each_user_has_three_generations_of_their_own
        gens = @db[:users].select_map(%i[sessions_gen given_gen ways_gen])
                          .flatten
        assert(gens.all? { GEN.match?(it.to_s) }, "a generation malformed")
        assert_equal 9, gens.uniq.size, "two generations are one"
    end

    def test_an_enrolment_has_an_id
        assert_match GEN, @db[:totps].get(:id).to_s
    end

    def test_one_invitation_per_user_the_newest_open
        kept = @db[:invites].order(:user).select_map(%i[user digest])
        assert_equal [%w[Bob newer], %w[alice open],
                      ["dora", "newest closed"]], kept
    end

    # A run again (one stopped before its version was kept) fills only
    # what is missing: the generations and ids of the first stay, so
    # that it signs nobody out.
    def test_a_run_again_keeps_what_the_first_filled
        gens = %i[name sessions_gen given_gen ways_gen]
        first = [@db[:users].order(:name).select_map(gens),
                 @db[:totps].select_map(:id)]
        @db[Sesam::Schema::TABLE].update(version: 8)
        Sequel::Migrator.run(@db, Sesam::Schema::DIRECTORY,
                             target: 9, table: Sesam::Schema::TABLE)
        assert_equal first, [@db[:users].order(:name).select_map(gens),
                             @db[:totps].select_map(:id)],
                     "a run again drew the generations anew"
    end

    def test_the_spent_table_is_there
        @db[:spent].insert(digest: "d", expires_at: 1)
        assert_equal 1, @db[:spent].count
    end

    def test_going_back_undoes_it
        Sequel::Migrator.run(@db, Sesam::Schema::DIRECTORY,
                             target: 8, table: Sesam::Schema::TABLE)
        refute @db.table_exists?(:spent)
        assert_empty @db[:users].columns! &
                     %i[name_key sessions_gen given_gen ways_gen]
        refute_includes @db[:totps].columns!, :id
        invite("Bob", "again")
        assert_equal 2, @db[:invites].where(user: "Bob").count
    end

    # Two names differing by case alone would share a key: refused, the
    # database left as it was, the names said.
    def test_two_names_differing_by_case_are_refused
        db = at_eight
        %w[carol Carol].each { user(db, it) }
        error = assert_raises(Sesam::Error) { Sesam.migrate(db) }
        assert_includes error.message, "Carol"
        assert_equal 8, Sesam::Schema.version(db)
    end

    private

    def at_eight
        db = Sequel.sqlite
        Sequel::Migrator.run(db, Sesam::Schema::DIRECTORY,
                             target: 8, table: Sesam::Schema::TABLE)
        db
    end

    # Several for each user: open and closed, older and newer.
    def invitations
        invite("alice", "used", used_at: 5)
        invite("alice", "lapsed", expires_at: 1)
        invite("alice", "open")
        invite("Bob", "older")
        invite("Bob", "newer")
        invite("dora", "closed", used_at: 5)
        invite("dora", "newest closed", expires_at: 1)
    end

    def user(db, name)
        db[:users].insert(name:, created_at: 0, sessions_since: 0,
                          given_since: 0)
    end

    def invite(user, digest, expires_at: FAR, used_at: nil)
        @db[:invites].insert(user:, digest:, created_at: 0, expires_at:,
                             used_at:)
    end
end
