# frozen_string_literal: true

require "delegate"

require "web_support"

# A request whose user is removed while it runs answers as if the
# caller had never been admitted, never a 500: 401 for the caller's
# own user, 404 invitation_closed for an invitation's, 404
# pending_closed for a pending sign-in's.
class UserGoneTest < Minitest::Test
    include WebSupport

    # A store that runs `race` (once) after the `nth` read of `after`
    # (a method and a table) returns.
    class Spy < SimpleDelegator
        attr_accessor :race, :after, :nth

        %i[first all locked].each do |read|
            define_method(read) do |table, **equal|
                super(table, **equal).tap { raced(read, table) }
            end
        end

        private

        def raced(read, table)
            ran = race
            return unless ran && after == [read, table]
            self.nth -= 1
            return if nth.positive?
            self.race = nil
            ran.call
        end
    end

    def setup
        super
        @store = Spy.new(@store)
    end

    def test_a_caller_removed_after_the_gate_is_not_signed_in
        signed_in_as_alice
        removed_after(:first, :users)
        assert_equal 401, call(:get, "/session"), last_response.body
        assert_equal "sign_in_required", reply["code"]
    end

    def test_an_invitation_whose_user_is_removed_is_closed
        token = users.invite("alice")
        removed_after(:all, :invites)
        assert_equal 404, call(:post, "/session/invite/check", { token: }),
                     last_response.body
        assert_equal "invitation_closed", reply["code"]
    end

    def test_a_pending_sign_in_whose_user_is_removed_is_closed
        pending = pending_sign_in
        removed_after(:locked, :users, nth: 2)
        assert_equal 404, call(:post, "/session/second/challenge",
                               { pending: }), last_response.body
        assert_equal "pending_closed", reply["code"]
    end

    private

    # alice removed once the `nth` `read` of `table` has returned.
    def removed_after(read, table, nth: 1)
        @store.after = [read, table]
        @store.nth = nth
        @store.race = -> { users.remove("alice") }
    end

    # alice's sign-in by password, waiting for her passkey: its token.
    def pending_sign_in
        @given = { proofs: %w[passkey] }
        @client = WebAuthn::FakeClient.new(ORIGIN)
        signed_in_as_alice
        register
        clear_cookies
        assert_equal 202, call(:post, "/session/password",
                               { name: "alice", password: PASSWORD })
        reply.dig("data", "pending")
    end

    def register
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = @client.create(challenge: reply.dig("data", "challenge"),
                              user_verified: true)
        call(:post, "/passkeys", { credential: made, label: "key" })
    end
end
