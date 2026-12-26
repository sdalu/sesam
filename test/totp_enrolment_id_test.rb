# frozen_string_literal: true

require "test_helper"

# A step is spent on the enrolment its code was checked against, by
# its id: one removed and enrolled again meanwhile (a new secret) is
# another enrolment, which a code of the old secret spends nothing of.
class TotpEnrolmentIdTest < Minitest::Test
    def setup
        @store = TestStore.fresh
        Sesam::Users.new(@store).add("alice")
        @totps = Sesam::Totps.new(@store)
    end

    def test_an_enrolment_is_given_back_with_its_id
        enrolled = @totps.enrol("alice", "sealed")
        assert_equal @totps.of("alice"), enrolled
        refute_nil enrolled.id, "an enrolment without an id"
    end

    def test_a_step_is_spent_on_the_enrolment_given
        enrolled = @totps.enrol("alice", "sealed")
        assert @totps.spend!(enrolled, 10), "a step not spent"
        refute @totps.spend!(enrolled, 10), "a step spent twice"
        assert_equal 10, @totps.of("alice").last_step
    end

    def test_a_step_of_an_enrolment_replaced_spends_nothing
        old = @totps.enrol("alice", "sealed")
        @totps.remove("alice")
        @totps.enrol("alice", "another")
        refute @totps.spend!(old, 10), "the new enrolment took an old step"
        assert_equal 0, @totps.of("alice").last_step
    end
end
