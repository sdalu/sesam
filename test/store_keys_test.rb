# frozen_string_literal: true

require "test_helper"

# Each key of Store::KEYS held by the suite's store (TestStore): a
# second row sharing it is refused, by insert as a Conflict and by
# claim as false, the first row kept as it was.
class StoreKeysTest < Minitest::Test
    # For each key, a row holding it and a second sharing it alone.
    ROWS = {
        users: { name_key: [{ name: "alice", name_key: "alice" },
                            { name: "Alice", name_key: "alice" }] },
        user_keys: { digest: [{ user: "alice", digest: "d" },
                              { user: "bob", digest: "d" }] },
        user_addresses: { address: [{ address: "192.0.2.7", user: "alice" },
                                    { address: "192.0.2.7", user: "bob" }] },
        invites: { digest: [{ user: "alice", digest: "d", expires_at: 1 },
                            { user: "bob", digest: "d", expires_at: 1 }],
                   user: [{ user: "alice", digest: "d1", expires_at: 1 },
                          { user: "alice", digest: "d2", expires_at: 1 }] },
        passkeys: { id: [{ id: "c", user: "alice", public_key: "p",
                           label: nil },
                         { id: "c", user: "bob", public_key: "p",
                           label: nil }] },
        totps: { user: [{ user: "alice", secret: "s" },
                        { user: "alice", secret: "t" }] },
        spent: { digest: [{ digest: "d", expires_at: 1 },
                          { digest: "d", expires_at: 2 }] },
        user_sessions: { id: %w[alice bob].map do |user|
            { id: "s", user:, how: "password", sessions_gen: "s",
              given_gen: "g", created_at: 1, seen_at: 1, expires_at: 2 }
        end }
    }.freeze

    def test_the_rows_cover_every_key
        covered = ROWS.transform_values { |keys| keys.keys.map { [it] } }
        assert_equal Sesam::Store::KEYS, covered
    end

    def test_an_insert_on_a_taken_key_is_a_conflict
        each_key do |store, table, first, second|
            store.insert(table, first)
            assert_raises(Sesam::Conflict, "#{table} lets two in") do
                store.insert(table, second)
            end
        end
    end

    def test_a_claim_on_a_taken_key_answers_false
        each_key do |store, table, first, second|
            assert store.claim(table, first), "#{table} claims nothing"
            refute store.claim(table, second), "#{table} claims twice"
            assert_equal 1, store.count(table), "#{table} took the second"
        end
    end

    private

    # A fresh store for each key, with the users rows point at.
    def each_key
        ROWS.each do |table, keys|
            keys.each_value do |(first, second)|
                store = TestStore.fresh
                %w[alice bob].each { owner(store, it) } unless table == :users
                yield store, table, row(table, first), row(table, second)
            end
        end
    end

    def owner(store, name)
        store.insert(:users, { name:, name_key: name, created_at: 0 })
    end

    # Every table but spent says when a row was made.
    def row(table, values)
        table == :spent ? values : { created_at: 0, **values }
    end
end
