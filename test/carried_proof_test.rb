# frozen_string_literal: true

require "minitest/mock"

require "web_support"

# A token carrying no proof before its data (a bare challenge or sealed
# secret, as one issued before CarriedProof wrapped them) is closed:
# CarriedProof reads no proof from it, and the route spending it
# refuses it as it does one lapsed (pending_closed), never a 500.
class CarriedProofTest < Minitest::Test
    include WebSupport

    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")

    def setup
        super
        @given = { second: %w[totp], totp: TOTP }
    end

    def test_a_bare_value_carries_no_proof
        assert_nil Sesam::Web::CarriedProof.unwrap("q8Zt3mY0bXr2dF9kLwPzVA"),
                   "a proof read from a bare challenge"
        sealed = TOTP.seal("alice", "A" * 32)
        assert_nil Sesam::Web::CarriedProof.unwrap(sealed),
                   "a proof read from a bare sealed secret"
    end

    def test_a_wrapped_value_gives_its_proof_and_data_back
        at = Time.at(1_700_000_000, 123, :millisecond)
        proved = Sesam::Proof::Proved.new(kind: "password", at:)
        carried = Sesam::Web::CarriedProof.wrap(proved, "a:b")
        assert_equal [proved, "a:b"], Sesam::Web::CarriedProof.unwrap(carried),
                     "the proof or its data not given back"
    end

    def test_a_pending_enrolment_carrying_no_proof_is_closed
        signed_in_as_alice
        pending = app.settings.sesam.tokens.issue(
            "totp", "alice", store: @store, data: TOTP.seal("alice", "A" * 32)
        )
        assert_equal 404, call(:post, "/totp", { pending:, totp: "000000" }),
                     "a pending enrolment carrying no proof not refused"
        assert_equal "pending_closed", reply["code"]
    end
end

# A passkey's registration whose ceremony carries no proof (its bare
# challenge, as a ceremony issued before CarriedProof wrapped it) is
# closed: 422 ceremony_closed, nothing registered, never a 500.
class CarriedProofPasskeyTest < Minitest::Test
    include WebSupport

    def setup
        super
        @client = WebAuthn::FakeClient.new(ORIGIN)
    end

    def test_a_registration_carrying_no_proof_is_closed
        signed_in_as_alice
        bare = ->(_proved, challenge) { challenge }
        Sesam::Web::CarriedProof.stub(:wrap, bare) do
            call(:post, "/passkeys/challenge", { current: PASSWORD })
        end
        assert_equal 422, call(:post, "/passkeys",
                               { credential: created(@client), label: "k" }),
                     "a ceremony carrying no proof not refused as closed"
        assert_equal "ceremony_closed", reply["code"]
        assert_equal 0, @store.count(:passkeys), "a passkey registered"
    end
end
