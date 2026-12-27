# frozen_string_literal: true

require "test_helper"

# A token signs the moment it was issued: one issued more than
# Spent::SKEW ahead of now is refused whatever the seconds it was made
# to last, and one whose expiry is past its issue and its purpose's
# longest is refused, however near now that expiry is. A token of the
# form without its issue time is refused.
class TokenIssuedTest < Minitest::Test
    NOW = Time.utc(2026, 11, 15, 12)
    SKEW = Sesam::Spent::SKEW
    SECRET = "s" * 40

    def setup
        @store = TestStore.fresh
        Sesam::Users.new(@store).add("alice")
        @tokens = Sesam::Tokens.new(SECRET)
    end

    def read(token, purpose = "app.email")
        @tokens.read(purpose, token, store: @store, now: NOW)
    end

    # A short token issued past the skew ahead: within the purpose's
    # longest by its expiry, past the skew by its issue.
    def test_a_short_token_issued_past_the_skew_ahead_is_refused
        ahead = @tokens.issue("app.email", "alice", store: @store,
                                                    now: NOW + SKEW + 1,
                                                    seconds: 60)
        assert_nil read(ahead), "a token issued past the skew ahead was taken"
        within = @tokens.issue("app.email", "alice", store: @store,
                                                     now: NOW + SKEW,
                                                     seconds: 60)
        refute_nil read(within), "a token issued within the skew was refused"
    end

    # Signed by hand under the purpose's key: what #issue never makes.
    def test_an_expiry_past_the_issue_and_the_longest_is_refused
        issued = NOW - 3600
        longest = Sesam::Tokens::LONGEST
        refute_nil read(signed(issued, issued + longest)),
                   "a token carrying its issue time was refused"
        assert_nil read(signed(issued, issued + longest + 1)),
                   "a token outlasting its purpose's longest was taken"
    end

    def test_a_token_without_its_issue_time_is_refused
        assert_nil read(signed(nil, NOW + 60)),
                   "a token of the form without its issue time was taken"
    end

    private

    # A token for app.email naming alice, issued at `issued` (left out
    # of the payload for nil), lasting until `expires`.
    def signed(issued, expires)
        gens = Sesam::Users.new(@store).gens("alice")
        fields = ["alice", "#{gens.sessions}.#{gens.given}",
                  issued && Sesam::Stamp.ms(issued), "bm9uY2Vub25jZQ", ""]
        key = OpenSSL::HMAC.digest("SHA256", SECRET, "sesam token app.email")
        Sesam::Signed.stamp(fields.compact.join(":"), expires, key)
    end
end
