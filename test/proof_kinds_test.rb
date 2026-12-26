# frozen_string_literal: true

require "test_helper"

# What each kind of proof says of itself, which the web layer reads
# instead of naming kinds: where a body carries it (field, extras), what
# is asked by default, how its tries are bounded, and what proves it.
class ProofKindsTest < Minitest::Test
    def proof(kind) = Sesam::Proofs[kind]

    def test_each_kind_says_where_a_body_carries_it
        fields = %w[password passkey totp code fresh].to_h do |kind|
            [kind, [proof(kind).field(:second), proof(kind).field(:confirm)]]
        end
        assert_equal({ "password" => [nil, "current"],
                       "passkey" => %w[credential credential],
                       "totp" => %w[totp totp], "code" => %w[code code],
                       "fresh" => [nil, nil] }, fields, "a kind's fields")
        assert_equal ["sent"], proof("code").extras(:confirm)
        assert_empty proof("totp").extras(:confirm)
    end

    # A mailed code is asked only where the application says.
    def test_a_mailed_code_is_never_asked_by_default
        refute proof("code").default?(:second), "a code asked by default"
        refute proof("code").default?(:confirm), "a code asked by default"
        assert proof("totp").default?(:second)
        assert proof("fresh").default?(:confirm)
    end

    # A wrong password is a sign-in's failure; any other proof's, a
    # second's, counted by name at a sign-in's second and by the
    # credential at a confirmation.
    def test_each_kind_says_how_its_tries_are_bounded
        password = proof("password").bound(:confirm)
        assert_equal %i[sign_in credential current_password_refused],
                     [password.keys, password.limit, password.refusal]
        second = proof("totp").bound(:second)
        assert_equal %i[second name second_refused],
                     [second.keys, second.limit, second.refusal]
        assert_equal :credential, proof("passkey").bound(:confirm).limit
    end

    def test_a_kind_is_found_by_name
        assert_instance_of Sesam::Proofs::Totp, proof("totp")
        assert_nil Sesam::Proofs["sms"]
    end
end
