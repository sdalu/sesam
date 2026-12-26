# frozen_string_literal: true

require "test_helper"

# What Users and Totps write fills every column the store's keys and
# generations read: a user's name_key and three generations of their
# own, an enrolment's id.
class UserRowTest < Minitest::Test
    GEN = /\A[A-Za-z0-9_-]{16}\z/
    GENS = %i[sessions_gen given_gen ways_gen].freeze

    def setup
        @store = TestStore.fresh
        @users = Sesam::Users.new(@store)
    end

    def test_a_user_added_has_a_name_key_and_generations
        @users.add("Alice")
        @users.add("bob")
        rows = @store.all(:users, order: [:name])
        assert_equal(%w[alice bob], rows.map { it[:name_key] })
        gens = rows.flat_map { it.values_at(*GENS) }
        assert(gens.all? { GEN.match?(it.to_s) }, "a generation malformed")
        assert_equal 6, gens.uniq.size, "two generations are one"
    end

    def test_an_enrolment_has_an_id
        @users.add("alice")
        Sesam::Totps.new(@store).enrol("alice", "sealed")
        assert_match GEN, @store.first(:totps)[:id].to_s
    end
end
