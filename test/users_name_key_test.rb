# frozen_string_literal: true

require "delegate"

require "test_helper"

# A name is one user's whatever its case through the store's key on
# name_key: found by that key, never by reading every user, and taken
# by the insert itself, so a writer who read the name free still meets
# the key.
class UsersNameKeyTest < Minitest::Test
    # A store that records the tables read whole, and can be made blind
    # to users, as a writer is whose read came before another's insert.
    class Spy < SimpleDelegator
        attr_reader :scans
        attr_accessor :blind

        def initialize(store)
            super
            @scans = []
        end

        def all(table, **)
            @scans << table
            blind && table == :users ? [] : super
        end

        def first(table, **)
            blind && table == :users ? nil : super
        end
    end

    def setup
        @spy = Spy.new(TestStore.fresh)
        @users = Sesam::Users.new(@spy)
        @users.add("alice")
    end

    def test_a_name_is_found_by_its_key_not_a_scan
        @spy.scans.clear
        assert_equal "alice", @users.named("ALICE")
        assert_empty @spy.scans, "every user read to find one"
    end

    # A name Users::NAME refuses has no key, and finds no user: lookup
    # and the throttle (Web::ThrottleKeys#try_key) take one name alike.
    def test_a_name_outside_name_has_no_key
        ["alice ", "ALICE\t", "\u212Aate", ""].each do |name|
            assert_nil Sesam::Users.name_key(name), name.inspect
            assert_nil @users.named(name), name.inspect
        end
        assert_equal "alice", Sesam::Users.name_key("Alice")
    end

    def test_a_name_taken_unseen_is_refused_as_existing
        @spy.blind = true
        error = assert_raises(Sesam::Users::Error) { @users.add("Alice") }
        assert_equal :user_exists, error.said.code
    end
end
