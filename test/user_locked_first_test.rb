# frozen_string_literal: true

require "delegate"

require "test_helper"

# Every call writing a user's row and what is theirs locks the user's
# row before anything else is written: two calls taking the two in
# opposite orders would each wait for the other on a database locking
# by row (a deadlock, one of them failed). The suite's stores serialize
# every write, so what is asserted is the order of the calls a store is
# given.
class UserLockedFirstTest < Minitest::Test
    # A store that writes down each call, and runs `race`, once, as the
    # user's row is locked.
    class Spy < SimpleDelegator
        attr_reader :calls
        attr_accessor :race

        def initialize(store)
            super
            @calls = []
        end

        %i[all first locked insert claim update delete].each do |call|
            define_method(call) do |table, *args, **equal|
                @calls << [call, table]
                raced if call == :locked
                super(table, *args, **equal)
            end
        end

        private

        def raced
            ran = race or return
            self.race = nil
            ran.call
        end
    end

    WRITES = %i[locked insert claim update delete].freeze
    LOCK = %i[locked users].freeze
    PASSWORD = "a long enough password"

    CALLS = {
        accept: lambda do |users, token|
            users.accept_invitation(token) { users.password!(it, PASSWORD) }
        end,
        invite: ->(users, _) { users.invite("alice") },
        uninvite: ->(users, _) { users.uninvite("alice") },
        recovery_withdrawn: ->(users, _) { users.recovery_withdrawn!("alice") },
        key: ->(users, _) { users.key("alice") },
        unkey: ->(users, _) { users.unkey("alice", 1) },
        address: ->(users, _) { users.address!("alice", "192.0.2.8") },
        unaddress: ->(users, _) { users.unaddress!("alice", "192.0.2.7") },
        remove: ->(users, _) { users.remove("alice") },
        remove_invited: lambda do |users, token|
            users.remove_invited("alice", token)
        end
    }.freeze

    # The same of what a passkey and an app are written by, given the
    # store.
    OWNED = {
        passkey_added: ->(store) { UserLockedFirstTest.passkey(store, "new") },
        passkey_removed: lambda do |store|
            Sesam::Passkeys.new(store).remove("alice", "held")
        end,
        passkeys_cleared: lambda do |store|
            Sesam::Passkeys.new(store).clear("alice")
        end,
        app_enrolled: lambda do |store|
            Sesam::Totps.new(store).enrol("alice", "sealed")
        end,
        app_removed: ->(store) { Sesam::Totps.new(store).remove("alice") }
    }.freeze

    def self.passkey(store, id)
        Sesam::Passkeys.new(store).add("alice", id:, public_key: "pk",
                                                sign_count: 0, label: nil)
    end

    def setup
        @store = Spy.new(TestStore.fresh)
        @users = Sesam::Users.new(@store)
        @users.add("alice")
        @users.key("alice")
        @users.address!("alice", "192.0.2.7")
        @token = @users.invite("alice")
        @store.calls.clear
    end

    CALLS.each do |name, call|
        define_method(:"test_#{name}_locks_the_user_first") do
            call.call(@users, @token)
            first = @store.calls.find { WRITES.include?(it[0]) }
            assert_equal LOCK, first, "written before the user was locked"
        end
    end

    OWNED.each do |name, call|
        define_method(:"test_#{name}_locks_the_user_first") do
            held(app: name != :app_enrolled)
            call.call(@store)
            writes = @store.calls.select { WRITES.include?(it[0]) }
            assert_equal LOCK, writes.first, "written before the lock"
            assert_operator writes.size, :>, 1, "nothing of theirs was written"
        end
    end

    # What was read before the lock may be gone once it is held.
    def test_the_invitation_is_read_again_under_the_lock
        assert_equal "alice", @users.accept_invitation(@token)
        after = @store.calls.drop(@store.calls.index(LOCK) || 99)
        assert_includes after.take_while { it[0] != :delete }, %i[all invites]
    end

    def test_an_invitation_withdrawn_before_the_lock_opens_nothing
        assert_closed_by { @users.uninvite("alice") }
    end

    def test_a_user_removed_before_the_lock_opens_nothing
        assert_closed_by { @users.remove("alice") }
    end

    private

    # alice holding a passkey, and an app where said.
    def held(app:)
        UserLockedFirstTest.passkey(@store, "held")
        Sesam::Totps.new(@store).enrol("alice", "sealed") if app
        @store.calls.clear
    end

    def assert_closed_by(&race)
        @store.race = race
        ran = false
        assert_nil(@users.accept_invitation(@token) { ran = true })
        assert_nil @store.race, "the user's row was not locked"
        refute ran, "the block ran"
    end
end
