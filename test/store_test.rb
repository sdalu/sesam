# frozen_string_literal: true

require "test_helper"

# What every store answers alike, run on the suite's store (TestStore):
# the suite runs once per store.
class StoreTest < Minitest::Test
    def setup = @store = TestStore.fresh

    # A block left early (throw, return, break) keeps its writes, as
    # one that ends does.
    def test_a_transaction_left_early_keeps_its_writes
        catch(:out) do
            @store.transaction do
                add("thrown")
                throw :out
            end
        end
        left_by_return
        [1].each { @store.transaction { add("broken") || break } }
        names = @store.all(:users, order: [:name]).map { it[:name] }
        assert_equal %w[broken returned thrown], names
    end

    # A row whose keys are free is claimed; one whose key is taken is
    # not, and the row holding it stays as it was.
    def test_a_claim_takes_a_free_key_only
        add("alice")
        assert @store.claim(:user_addresses, address("192.0.2.7", "alice")),
               "a free key is not claimed"
        refute @store.claim(:user_addresses, address("192.0.2.7", "other")),
               "a taken key is claimed"
        assert_equal(["alice"],
                     @store.all(:user_addresses).map { it[:user] })
    end

    def test_a_claim_in_a_transaction_answers_alike
        add("alice")
        got = @store.transaction do
            [@store.claim(:user_addresses, address("192.0.2.7", "alice")),
             @store.claim(:user_addresses, address("192.0.2.7", "alice"))]
        end
        assert_equal [true, false], got, "a claim in a transaction differs"
        assert_equal 1, @store.count(:user_addresses)
    end

    def test_an_insert_on_a_taken_key_is_a_conflict
        add("alice")
        @store.insert(:user_addresses, address("192.0.2.7", "alice"))
        assert_raises(Sesam::Conflict) do
            @store.insert(:user_addresses, address("192.0.2.7", "alice"))
        end
        assert_equal 1, @store.count(:user_addresses)
    end

    # Strictly before the bound: a row at it stays.
    def test_delete_before_removes_the_rows_under_the_bound
        [10, 20, 30].each do |at|
            @store.insert(:users, { name: "u#{at}", created_at: at })
        end
        assert_equal 1, @store.delete_before(:users, :created_at, 20),
                     "the count of rows removed is off"
        assert_equal(%w[u20 u30],
                     @store.all(:users, order: [:name]).map { it[:name] })
    end

    def test_every_store_answers_claim_and_delete_before
        assert_includes Sesam::STORE, :claim
        assert_includes Sesam::STORE, :delete_before
        assert Sesam::STORE.all? { @store.respond_to?(it) },
               "a store lacks a call of Sesam::STORE"
    end

    private

    def address(ip, user) = { address: ip, user:, created_at: 0 }

    def add(name) = @store.insert(:users, { name:, created_at: 0 })

    def left_by_return
        @store.transaction do
            add("returned")
            return
        end
    end
end
