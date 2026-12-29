# frozen_string_literal: true

require "minitest/mock"

require "totp_held"

# How many hashes spending an invitation on a password makes (@hashes).
module InviteHashes
    NEW = "another long enough password"

    def setup
        super
        @hashes = 0
    end

    private

    # The invitation spent on NEW, Password.digest counted around it.
    def accept(token, password: NEW, **given)
        digest = Sesam::Password.method(:digest)
        counting = lambda do |*args, **opts|
            @hashes += 1
            digest.call(*args, **opts)
        end
        Sesam::Password.stub(:digest, counting) do
            call(:post, "/session/invite", { token:, password:, **given })
        end
    end
end

# An invitation spent on a password is an open route: the password is
# hashed (scrypt, Password.digest) only once the token has been found
# open, a lookup counted by address. A token that opens nothing, or a
# caller already refused for too many, costs no hash.
class InviteHashAfterLookupTest < Minitest::Test
    include WebSupport
    include InviteHashes

    def setup
        super
        @given = { limits: { lookups_by_peer: 2 } }
    end

    def test_an_unknown_token_costs_no_hash
        assert_refusal 404, "invitation_closed", accept("not a token")
        assert_equal 0, @hashes, "hashed before the lookup"
    end

    def test_an_unknown_token_is_counted
        2.times { accept("not a token") }
        assert_refusal 429, "too_many_tries",
                       accept(users.invite("alice")),
                       "an unknown token went uncounted"
        assert_equal 0, @hashes, "hashed for a caller refused"
    end

    def test_an_open_token_is_hashed_once
        assert_equal 200, accept(users.invite("alice"))
        assert_equal 1, @hashes, "not hashed once"
        assert users.password_match?("alice", NEW)
    end
end

# Nor does an open token whose spend asks a second proof the body
# lacks, or one no list names: refused before the hash, whoever holds
# the link sending it as often as they like, uncounted. The password's
# own refusal is said first still.
class InviteHashAfterProofsTest < Minitest::Test
    include TotpHeld
    include InviteHashes

    def test_a_proof_not_given_costs_no_hash
        token = users.invite("alice", recovery: true)
        assert_refusal 403, "confirmation_required", accept(token)
        assert_equal ["totp", { "by" => "totp" }],
                     reply.values_at("field", "values")
        assert_equal 0, @hashes, "hashed for a spend with no code"
        assert_equal 200, accept(token, totp: code)
        assert_equal 1, @hashes, "not hashed once"
    end

    def test_a_proof_no_list_names_costs_no_hash
        @given = { recovery: {} }
        token = users.invite("alice", recovery: true)
        assert_refusal 403, "recovery_unavailable", accept(token)
        assert_equal 0, @hashes, "hashed for a link that cannot be spent"
    end

    def test_a_password_refused_is_said_before_the_proof_missing
        token = users.invite("alice", recovery: true)
        assert_refusal 422, "password_too_short", accept(token, password: "no")
    end
end
