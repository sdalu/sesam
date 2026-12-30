# frozen_string_literal: true

require "passkey_answers"
require "web_support"

# What an application gives for a user or lets them do as another: none
# of it made for one locked, nor of use, and nothing made meanwhile
# opens once they are unlocked.
class LockingGivenTest < Minitest::Test
    include WebSupport

    def test_no_link_nor_token_is_made_for_one_locked
        users.lock!("alice")
        ["/link/alice", "/email/ask/alice"].each do |path|
            error = assert_raises(Sesam::Users::Error, path) do
                call(:post, path, {}, peer: LAN)
            end
            assert_equal :user_locked, error.said.code
        end
    end

    # The core's, without the web: opened by no one meanwhile, nor after.
    def test_a_token_of_the_core_s_made_meanwhile_opens_nothing
        users.lock!("alice")
        gens = users.gens("alice")
        made = Array.new(2) do
            session.tokens.issue("app.email", "alice", store: @store, gens:)
        end
        assert_nil opened(made.first)
        users.unlock!("alice")
        assert_nil opened(made.last)
    end

    def test_a_session_of_the_core_s_made_meanwhile_opens_nothing
        users.lock!("alice")
        cookie = cookie_env("alice")
        refute access.allow?(from(WAN, **cookie))
        users.unlock!("alice")
        refute access.allow?(from(WAN, **cookie)), "it opened once unlocked"
    end

    # bruno, an administrator, acting as alice: kept out of that too. A
    # link he made for her is hers.
    def test_one_acting_as_another_is_kept_out
        acting = as("as")
        linked = as("link")
        assert_equal [true, true], allowed(acting, linked)
        users.lock!("bruno")
        assert_equal [false, true], allowed(acting, linked)
    end

    # The core's own ceremony names no one locked.
    def test_a_passkey_checked_by_the_core_names_no_one
        held = registered
        assert_equal "alice", checked(*held)
        users.lock!("alice")
        assert_nil checked(*held)
    end

    private

    def opened(token)
        session.tokens.spend!("app.email", token, store: @store)
    end

    # The cookie of a session as alice, given `how` by bruno.
    def as(how)
        value = session.cookie_for("alice", "/", how:, by: "bruno",
                                                 gens: gens_of("alice"))[:value]
        from(WAN, "HTTP_COOKIE" => "__Host-sesam_session=#{value}")
    end

    def checked(passkey, keys, client)
        challenge = passkey.authentication.challenge
        answer = client.get(challenge:, user_verified: true)
        passkey.authenticate!(answer, challenge, keys)
    end

    def allowed(*requests) = requests.map { access.allow?(it) }

    def registered
        passkey = Sesam::Passkey.new(ORIGIN)
        keys = Sesam::Passkeys.new(@store)
        options = passkey.registration_for("alice", keys)
        client = WebAuthn::FakeClient.new(ORIGIN)
        made = client.create(challenge: options.challenge, user_verified: true)
        passkey.register!("alice", made, options.challenge, keys, label: nil)
        [passkey, keys, client]
    end
end
