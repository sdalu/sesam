# frozen_string_literal: true

require "test_helper"

# A value spends once, kept in the store until it lapses (Spent): a
# second process, or the same one restarted, finds it spent too.
class SpentTest < Minitest::Test
    NOW = Time.utc(2026, 11, 15, 12)

    def setup
        @store = TestStore.fresh
    end

    def spent = Sesam::Spent.new(@store)

    def test_a_value_spends_once
        assert spent.spend!("abc", expires: NOW + 300, now: NOW)
        refute spent.spend!("abc", expires: NOW + 300, now: NOW + 299),
               "a value spent twice"
        assert spent.spend!("def", expires: NOW + 300, now: NOW)
    end

    def test_another_spent_on_the_same_store_sees_it
        spent.spend!("abc", expires: NOW + 300, now: NOW)
        assert Sesam::Spent.new(@store).spent?("abc", now: NOW + 1),
               "a spend was kept by the object alone"
    end

    def test_the_value_is_kept_as_its_digest
        spent.spend!("abc", expires: NOW + 300, now: NOW)
        digest = OpenSSL::Digest.hexdigest("SHA256", "abc")
        refute_nil @store.first(:spent, digest:), "no digest kept"
        assert_nil @store.first(:spent, digest: "abc"), "the value was kept"
    end

    def test_what_lapsed_spends_again
        spent.spend!("abc", expires: NOW + 300, now: NOW)
        lapsed = NOW + 301 + Sesam::Spent::SKEW
        refute spent.spent?("abc", now: lapsed), "a lapsed one counts"
        assert spent.spend!("abc", expires: lapsed + 300, now: lapsed)
    end

    def test_a_spend_removes_the_lapsed
        spent.spend!("old", expires: NOW + 100, now: NOW)
        spent.spend!("new", expires: NOW + 300, now: NOW)
        spent.spend!("later", expires: NOW + 900,
                              now: NOW + 200 + Sesam::Spent::SKEW)
        assert_equal 2, @store.count(:spent), "a lapsed row was kept"
    end

    def test_a_spend_rolled_back_is_none
        @store.transaction do
            spent.spend!("abc", expires: NOW + 300, now: NOW)
            @store.rollback!
        end
        refute spent.spent?("abc", now: NOW), "a spend outlived its rollback"
    end
end
