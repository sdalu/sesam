# frozen_string_literal: true

require "delegate"

require "web_support"

# Where a check reads a user's row and a later write of the same
# transaction depends on it, the read locks the row (Store#locked: a
# SELECT ... FOR NO KEY UPDATE on PostgreSQL, FOR UPDATE on another
# database that has it; SQLite and JsonStore serialize every write
# already, so the suite sees the ask, not the lock). The gate's reads
# write nothing after them, and take no lock and open no transaction
# (on SQLite one takes the write lock as it begins): a key's identity
# is its key, its owner's row and its key again, read plainly, so that
# a key whose owner was removed and added again is still refused,
# never given the new account's generations.
class LockedReadsTest < Minitest::Test
    include WebSupport

    # A store that writes down each locked read (table, and whether in
    # a transaction) and each transaction opened, and runs `race`
    # (once) as it reads the users table.
    class Spy < SimpleDelegator
        attr_reader :locks, :opened
        attr_accessor :race

        def initialize(store)
            super
            @locks = []
            @opened = []
        end

        def locked(table, **)
            @locks << [table, in_transaction?]
            raced(table)
            super
        end

        def transaction(&)
            @opened << in_transaction?
            super
        end

        def first(table, **)
            raced(table)
            super
        end

        private

        def raced(table)
            ran = race
            return unless table == :users && ran
            self.race = nil
            ran.call
        end
    end

    def setup
        super
        @store = Spy.new(@store)
        @given = {}
    end

    # Each read a later write depends on, and whether it locks the
    # user's row inside a transaction.
    SITES = {
        identity: lambda { |t|
            t.transaction { t.users.identity("alice", how: "password") }
        },
        gens: ->(t) { t.transaction { t.users.gens("alice") } },
        invite: ->(t) { t.users.invite("alice", recovery: true) },
        token: lambda(&:token_spent)
    }.freeze

    def test_each_read_a_write_depends_on_locks_the_user_s_row
        unlocked = SITES.reject do |_site, made|
            @store.locks.clear
            made.call(self)
            @store.locks.include?([:users, true])
        end
        assert_empty unlocked.keys, "read without the user's row locked"
    end

    # The gate's reads, a key's and a session's: no lock taken, no
    # transaction opened.
    GATE = {
        key: ->(t) { t.key_found(ALICE) },
        session: ->(t) { t.session_found("alice") }
    }.freeze

    def test_the_gate_s_reads_take_no_write_lock
        locking = GATE.select do |_read, made|
            @store.locks.clear
            @store.opened.clear
            refute_nil made.call(self), "the gate admitted no one"
            @store.locks.any? || @store.opened.any?
        end
        assert_empty locking.keys, "a gate's read locked or opened a " \
                                   "transaction"
    end

    def test_a_confirmation_locks_the_caller_s_row_as_it_spends
        signed_in_as_alice
        @store.locks.clear
        assert_equal 200, call(:post, "/passkeys/challenge",
                               { current: PASSWORD })
        assert_includes @store.locks, [:users, true],
                        "the caller's generations read unlocked"
    end

    def test_a_key_whose_owner_was_added_again_is_refused
        @store.race = lambda {
            users.remove("alice")
            users.add("alice")
        }
        assert_nil key_found(ALICE),
                   "the old key was given the new account's generations"
    end

    def test_a_key_whose_owner_is_gone_is_refused
        @store.__getobj__.delete(:users, name: "alice")
        assert_nil key_found(ALICE), "a key admitted with no account"
    end

    def key_found(key)
        Sesam::Credential.new(settings)
                         .found_for(from(WAN, "HTTP_AUTHORIZATION" =>
                                                  "Bearer #{key}"))
    end

    def session_found(name)
        Sesam::Credential.new(settings).found_for(from(WAN, **cookie_env(name)))
    end

    # A pending token for alice, spent: its generations checked.
    def token_spent
        tokens = settings.tokens
        token = tokens.issue("second", "alice", store: @store)
        @store.locks.clear
        tokens.spend!("second", token, store: @store)
    end

    def transaction(&) = @store.transaction(&)

    def users = Sesam::Users.new(@store)
end
