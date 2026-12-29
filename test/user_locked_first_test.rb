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

        %i[all first locked insert update delete].each do |call|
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

    WRITES = %i[locked insert update delete].freeze
    LOCK = %i[locked users].freeze
    PASSWORD = "a long enough password"

    CALLS = {
        accept: lambda do |users, token|
            users.accept_invitation(token) { users.password!(it, PASSWORD) }
        end,
        invite: ->(users, _) { users.invite("alice") },
        uninvite: ->(users, _) { users.uninvite("alice") },
        recovery_withdrawn: ->(users, _) { users.recovery_withdrawn!("alice") },
        remove: ->(users, _) { users.remove("alice") }
    }.freeze

    def setup
        @store = Spy.new(TestStore.fresh)
        @users = Sesam::Users.new(@store)
        @users.add("alice")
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

    def assert_closed_by(&race)
        @store.race = race
        ran = false
        assert_nil(@users.accept_invitation(@token) { ran = true })
        assert_nil @store.race, "the user's row was not locked"
        refute ran, "the block ran"
    end
end
