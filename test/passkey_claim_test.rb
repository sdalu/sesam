# frozen_string_literal: true

require "delegate"

require "test_helper"

# A credential id is claimed through the store's key on it: a new one
# inserted, one its owner registers again updated in place, never
# deleted and inserted again (a moment where the id is free for
# another user to take), and another user's refused, theirs untouched.
class PasskeyClaimTest < Minitest::Test
    # A store that records the deletes it is asked for.
    class Spy < SimpleDelegator
        attr_reader :deletes

        def initialize(store)
            super
            @deletes = []
        end

        def delete(table, **)
            @deletes << table
            super
        end
    end

    def setup
        @spy = Spy.new(TestStore.fresh)
        users = Sesam::Users.new(@spy)
        %w[alice bob].each { users.add(it) }
        @passkeys = Sesam::Passkeys.new(@spy)
        add("alice", "phone")
    end

    def test_registered_again_it_is_updated_in_place
        add("ALICE", "new phone")
        refute_includes @spy.deletes, :passkeys,
                        "the record was deleted and inserted"
        assert_equal(["new phone"], @passkeys.of("alice").map(&:label))
    end

    def test_another_user_s_id_is_refused_theirs_kept
        assert_raises(Sesam::Passkeys::Error) { add("bob", "mine now") }
        assert_equal(["phone"], @passkeys.of("alice").map(&:label))
        assert_empty @passkeys.of("bob")
    end

    private

    def add(name, label)
        @passkeys.add(name, id: "cred-1", public_key: "pk", sign_count: 0,
                            label:)
    end
end
