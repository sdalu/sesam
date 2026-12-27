# frozen_string_literal: true

require "delegate"

require "test_helper"

# A listing of the users (Users#list) is of those still there as it
# reads each: one removed while it runs is left out, never a
# Users::Error user_unknown for the whole listing.
class UsersListTest < Minitest::Test
    # A store removing bruno once the users' rows are read.
    class Removing < SimpleDelegator
        def all(table, **)
            super.tap do
                Sesam::Users.new(__getobj__).remove("bruno") if table == :users
            end
        end
    end

    def setup
        @store = TestStore.fresh
        users = Sesam::Users.new(@store)
        %w[alice bruno carol].each { users.add(it) }
    end

    def test_a_user_removed_while_listed_is_left_out
        listed = Sesam::Users.new(Removing.new(@store)).list
        assert_equal %w[alice carol], listed.map(&:name),
                     "a user removed meanwhile listed, or the listing cut"
    end
end
