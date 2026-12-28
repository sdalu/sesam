# frozen_string_literal: true

require "minitest/mock"

require "web_support"

# An invitation spent on a password is an open route: the password is
# hashed (scrypt, Password.digest) only once the token has been found
# open, a lookup counted by address. A token that opens nothing, or a
# caller already refused for too many, costs no hash.
class InviteHashAfterLookupTest < Minitest::Test
    include WebSupport

    NEW = "another long enough password"

    def setup
        super
        @hashes = 0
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

    private

    # The invitation spent on NEW, Password.digest counted around it.
    def accept(token)
        digest = Sesam::Password.method(:digest)
        counting = lambda do |*args, **opts|
            @hashes += 1
            digest.call(*args, **opts)
        end
        Sesam::Password.stub(:digest, counting) do
            call(:post, "/session/invite", { token:, password: NEW })
        end
    end
end
