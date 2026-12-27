# frozen_string_literal: true

require "web_support"

# A credential id registered already is refused, never updated,
# whoever holds it (WebAuthn: a credential id is refused when already
# registered): Passkeys#add raises Passkeys::Taken, the routes answer
# 422 passkey_registered. And the counter's compare-and-set names the
# public key the assertion was verified against, so that one verified
# against a record since replaced updates nothing.
class PasskeyRegisteredTest < Minitest::Test
    include WebSupport

    def setup
        super
        @keys = Sesam::Passkeys.new(@store)
        @keys.add("alice", id: "c1", public_key: "pk", sign_count: 3,
                           label: "phone")
    end

    def test_an_id_its_owner_registered_already_is_refused
        assert_raises(Sesam::Passkeys::Taken) { add("alice") }
        kept = @keys.find("alice", "c1")
        assert_equal %w[pk phone], [kept.public_key, kept.label],
                     "the record was replaced"
    end

    def test_an_id_another_holds_is_refused_as_registered
        assert_raises(Sesam::Passkeys::Taken) { add("bruno") }
        assert_equal "alice", @keys.owner_of("c1")
    end

    def test_a_counter_verified_against_a_key_replaced_is_not_kept
        found = @keys.find("alice", "c1")
        @store.update(:passkeys, { public_key: "another" }, id: "c1")
        refute @keys.seen!(found, 7),
               "an assertion against a replaced key moved its counter"
        assert_equal 3, @keys.find("alice", "c1").sign_count
    end

    def test_the_route_refuses_a_registered_id
        signed_in_as_alice
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = created(WebAuthn::FakeClient.new(ORIGIN))
        @keys.add("bruno", id: made["id"], public_key: "pk", sign_count: 0,
                           label: "his")
        assert_equal [422, "passkey_registered"],
                     [call(:post, "/passkeys", { credential: made }),
                      reply["code"]],
                     "a registered id not answered passkey_registered"
    end

    private

    def add(name)
        @keys.add(name, id: "c1", public_key: "pk2", sign_count: 0,
                        label: "tablet")
    end
end
