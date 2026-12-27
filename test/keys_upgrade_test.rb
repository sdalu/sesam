# frozen_string_literal: true

require "json"

require "json_store_support"

# Format 5 to 6, as migration 9 is to a database: a table of spent
# values; each user a lower-case key of their name and three random
# generations; each TOTP enrolment an id; one invitation per user, of
# several the newest open one, else the newest.
class KeysUpgradeTest < Minitest::Test
    include JsonStoreSupport

    FAR = 4_102_444_800_000
    GEN = /\A[A-Za-z0-9_-]{16}\z/
    GENS = %i[sessions_gen given_gen ways_gen].freeze

    def test_each_user_has_a_name_key_and_generations
        write(users: [user("alice"), user("Bob")])
        rows = @store.all(:users, order: [:name])
        assert_equal(%w[bob alice], rows.map { it[:name_key] })
        gens = rows.flat_map { it.values_at(*GENS) }
        assert(gens.all? { GEN.match?(it.to_s) }, "a generation malformed")
        assert_equal 6, gens.uniq.size, "two generations are one"
    end

    def test_an_enrolment_has_an_id
        write(users: [user("alice")],
              totps: [{ user: "alice", secret: "s", last_step: 0,
                        created_at: 0 }])
        assert_match GEN, @store.first(:totps)[:id].to_s
    end

    # The step alone: format 8 to 9 withdraws the open invitations it
    # keeps (migration 14).
    def test_one_invitation_per_user_the_newest_open
        doc = { users: [user("alice"), user("Bob"), user("dora")],
                invites: invitations }
        Sesam::JsonStore::Upgrades::STEPS.fetch(5).call(doc)
        kept = doc[:invites].sort_by { it[:user] }
                            .map { it.values_at(:user, :digest) }
        assert_equal [%w[Bob newer], %w[alice open],
                      ["dora", "newest closed"]], kept
    end

    def test_the_spent_table_is_there
        write({})
        assert @store.claim(:spent, { digest: "d", expires_at: 1 })
        assert_equal Sesam::JsonStore::Disk::FORMAT,
                     JSON.parse(File.read(@path))["sesam"]
    end

    def test_two_names_differing_by_case_are_refused
        write(users: [user("carol"), user("Carol")])
        error = assert_raises(Sesam::Error) { @store.count(:users) }
        assert_includes error.message, "Carol"
    end

    private

    def write(tables)
        doc = Sesam::JsonStore::Disk.empty.merge(sesam: 5, ids:
                                                 { user_keys: 0,
                                                   invites: 7 })
        doc.delete(:spent)
        File.write(@path, JSON.generate(doc.merge(tables)))
    end

    # Several for each user: open and closed, older and newer.
    def invitations
        [invite(1, "alice", "used", used_at: 5),
         invite(2, "alice", "lapsed", expires_at: 1),
         invite(3, "alice", "open"),
         invite(4, "Bob", "older"), invite(5, "Bob", "newer"),
         invite(6, "dora", "closed", used_at: 5),
         invite(7, "dora", "newest closed", expires_at: 1)]
    end

    def user(name)
        { name:, created_at: 0, sessions_since: 0, given_since: 0 }
    end

    def invite(id, user, digest, expires_at: FAR, used_at: nil)
        { id:, user:, digest:, created_at: 0, expires_at:, used_at: }
    end
end
