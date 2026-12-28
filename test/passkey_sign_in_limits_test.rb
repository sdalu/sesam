# frozen_string_literal: true

require "passkey_answers"
require "web_support"

# Passkey sign-ins counted by client, as password sign-ins are: past
# the limit of refused assertions a client is refused 429 before its
# answer is checked, so that a refused one spends nothing in the store
# (a challenge's row, a whole document rewritten on JsonStore); and the
# challenges a client asks for are counted too, under a looser limit,
# since each costs a token and a cookie.
class PasskeySignInLimitsTest < Minitest::Test
    include WebSupport

    FAILURES = Sesam::Settings::LIMITS[:passkey_by_peer]
    CHALLENGES = Sesam::Settings::LIMITS[:challenges_by_peer]
    ELSEWHERE = "203.0.113.8"

    def setup
        super
        @client = WebAuthn::FakeClient.new(ORIGIN)
        signed_in_as_alice
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = @client.create(challenge: reply.dig("data", "challenge"),
                              user_verified: true)
        call(:post, "/passkeys", { credential: made, label: "phone" })
        call(:delete, "/session")
        clear_cookies
    end

    def test_refused_assertions_are_counted_by_client
        FAILURES.times do
            assert_refusal 403, "passkey_refused", refused_sign_in
        end
        spent = @store.all(:spent).size
        assert_equal 429, refused_sign_in, "refused past the limit"
        assert_equal "too_many_tries", reply["code"]
        assert_equal spent, @store.all(:spent).size,
                     "a sign-in past the limit spent its challenge"
        assert_equal 200, sign_in(ELSEWHERE, user_verified: true),
                     "another client was held up"
    end

    def test_challenges_are_counted_by_client
        CHALLENGES.times do
            assert_equal 200, call(:post, "/session/challenge")
        end
        assert_equal 429, call(:post, "/session/challenge"),
                     "challenges past the limit were issued"
        assert_equal "too_many_tries", reply["code"]
        assert_equal 200, call(:post, "/session/challenge", peer: ELSEWHERE)
    end

    def test_the_challenges_limit_is_looser_than_the_failures
        assert_operator CHALLENGES, :>, FAILURES
    end

    private

    def refused_sign_in = sign_in(WAN, user_verified: false)

    # A sign-in from `peer` with alice's passkey, its user verified or
    # not: the status.
    def sign_in(peer, user_verified:)
        clear_cookies
        call(:post, "/session/challenge", peer:)
        got = @client.get(challenge: reply.dig("data", "challenge"),
                          user_verified:,
                          user_handle: PasskeyAnswers.handle("alice"))
        call(:post, "/session", { credential: got }, peer:)
    end
end
