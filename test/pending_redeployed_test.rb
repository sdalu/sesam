# frozen_string_literal: true

require "totp_held"

# What both tests below share.
module Redeployed
    # The application given Settings of `given` over the same store and
    # bound again, as a redeploy would leave it, the block given it
    # first.
    def redeployed(**given)
        yield app if block_given?
        app.set :test_settings, settings(**given)
        WebSupport.bind(app)
    end
end

# A pending sign-in carries its first kind and the second kinds asked
# when it was issued: completed after a redeploy whose settings no
# longer declare one of them (Settings#sign_in for the first,
# Settings#second for the second), it is closed (404 pending_closed),
# never a session those settings do not allow.
class PendingRedeployedTest < Minitest::Test
    include WebSupport
    include Redeployed

    def setup
        super
        @given = { second: %w[passkey] }
        @client = WebAuthn::FakeClient.new(ORIGIN)
        signed_in_as_alice
        register
        clear_cookies
    end

    def test_a_second_kind_no_longer_declared_closes_it
        pending, got = signed_by_passkey
        redeployed(second: [])
        assert_refusal 404, "pending_closed",
                       call(:post, "/session/second",
                            { pending:, credential: got })
        assert_refusal 401, "sign_in_required", call(:get, "/secret")
    end

    def test_its_challenge_is_closed_too
        pending, = signed_by_passkey
        redeployed(second: [])
        assert_refusal 404, "pending_closed",
                       call(:post, "/session/second/challenge", { pending: })
    end

    private

    def register
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        call(:post, "/passkeys", { credential: created(@client) })
    end

    # The password given and the passkey's answer to the second
    # challenge, before any redeploy: the pending token and the answer.
    def signed_by_passkey
        assert_equal 202, call(:post, "/session/password",
                               { name: "alice", password: PASSWORD })
        pending = reply.dig("data", "pending")
        assert_equal 200, call(:post, "/session/second/challenge",
                               { pending: })
        [pending, @client.get(challenge: reply.dig("data", "challenge"))]
    end
end

# The first kind: a password no longer a way in closes a pending
# sign-in it began, the app's code given.
class PendingFirstRedeployedTest < Minitest::Test
    include TotpHeld
    include Redeployed

    def test_a_first_kind_no_longer_declared_closes_it
        pending = first_proof
        redeployed(**@given, sign_in: %w[passkey]) do |_app|
            hooks.define_method(:second_by) { |*| %w[totp] }
        end
        assert_refusal 404, "pending_closed",
                       call(:post, "/session/second",
                            { pending:, totp: code })
        assert_refusal 401, "sign_in_required", call(:get, "/secret")
    end

    private

    def first_proof
        users.password!("alice", PASSWORD)
        assert_equal 202, call(:post, "/session/password",
                               { name: "alice", password: PASSWORD })
        reply.dig("data", "pending")
    end
end
