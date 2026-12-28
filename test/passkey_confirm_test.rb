# frozen_string_literal: true

require "web_support"

# A passkey is a way in: adding or removing one is confirmed as a
# password change is, so that no session left open and no key mints a
# passkey, and with it a fresh proof; and a ceremony's answer counts
# for that ceremony and that caller alone.
class PasskeyConfirmTest < Minitest::Test
    include WebSupport

    def setup
        super
        @client = WebAuthn::FakeClient.new(ORIGIN)
    end

    # bruno has a key and no password: the key adds no passkey, so it
    # never becomes a passkey sign-in and a fresh proof. A key changes
    # no way in (session_required).
    def test_a_key_adds_no_passkey
        key = { "HTTP_AUTHORIZATION" => "Bearer #{BRUNO}" }
        assert_equal 403, call(:post, "/passkeys/challenge", {}, **key)
        assert_equal "session_required", reply["code"]
        assert_equal 403, add_with_a_sign_in_challenge(key)
        assert_equal "session_required", reply["code"]
        assert_no_passkey_for("bruno")
        assert_refusal 403, "proof_required", call(:post, "/confirm", {}, **key)
    end

    # A session older than fresh_for, though still open, adds none
    # either for a user with no password.
    def test_a_stale_session_adds_no_passkey
        jar_held("bruno", ago: 3000)
        assert_equal 200, call(:get, "/secret")
        assert_equal 403, call(:post, "/passkeys/challenge", {})
        assert_equal "proof_required", reply["code"]
        assert_no_passkey_for("bruno")
    end

    # A user with a password gives it, however old the session.
    def test_a_password_user_adds_by_their_password
        users.password!("alice", PASSWORD)
        jar_held("alice", ago: 3000)
        assert_equal 403, call(:post, "/passkeys/challenge", {})
        assert_equal "confirmation_required", reply["code"]
        assert_equal 403, challenge("not the password")
        assert_equal "current_password_refused", reply["code"]
        assert_equal 201, register(PASSWORD)
    end

    # A fresh session of a user with no password adds one.
    def test_a_fresh_session_adds
        jar_held("bruno", ago: 0)
        assert_equal 201, register(nil)
        assert_equal [:notify, "bruno", :passkey_added], @told.last
    end

    # Another ceremony's challenge, or another caller's, is refused.
    def test_a_sign_in_s_ceremony_registers_nothing
        jar_held("bruno", ago: 0)
        assert_equal 422, add_with_a_sign_in_challenge({})
        assert_equal "ceremony_closed", reply["code"]
    end

    def test_the_ceremony_is_the_caller_s_own
        users.password!("alice", PASSWORD)
        jar_held("alice", ago: 0)
        challenge(PASSWORD)
        made = @client.create(challenge: reply.dig("data", "challenge"),
                              user_verified: true)
        jar_held("bruno", ago: 0, keep: true)
        assert_equal 422, call(:post, "/passkeys", { credential: made })
        assert_equal "ceremony_closed", reply["code"]
    end

    # Removing is confirmed too, and told: by the passkey, accepted, a
    # fresh sign-in no longer enough where it can be given.
    def test_removing_is_confirmed
        jar_held("bruno", ago: 0)
        register(nil)
        id = passkey_id
        assert_equal 403, call(:delete, "/passkeys/#{id}", {})
        assert_equal ["confirmation_required", { "by" => "passkey" }],
                     reply.values_at("code", "values")
        assert_equal 200, call(:delete, "/passkeys/#{id}",
                               { credential: asserted })
        assert_equal [:notify, "bruno", :passkey_removed], @told.last
    end

    private

    def challenge(current)
        call(:post, "/passkeys/challenge", { current: }.compact)
    end

    def register(current)
        challenge(current)
        made = @client.create(challenge: reply.dig("data", "challenge"),
                              user_verified: true)
        call(:post, "/passkeys", { credential: made, label: "phone" })
    end

    # An answer made for a sign-in's challenge, posted as a new passkey.
    def add_with_a_sign_in_challenge(headers)
        call(:post, "/session/challenge")
        made = @client.create(challenge: reply.dig("data", "challenge"),
                              user_verified: true)
        call(:post, "/passkeys", { credential: made }, **headers)
    end

    def asserted
        call(:post, "/session/confirm/challenge")
        @client.get(challenge: reply.dig("data", "challenge"),
                    user_verified: true)
    end

    def passkey_id
        call(:get, "/passkeys")
        reply["data"].first["id"]
    end

    def assert_no_passkey_for(name)
        assert_empty(Sesam::Passkeys.new(@store).of(name))
    end

    # The browser's jar holding `name`'s session, given `ago` seconds
    # ago, beside what it held where `keep` (a ceremony begun).
    def jar_held(name, ago:, keep: false)
        clear_cookies unless keep
        value = session.cookie_for(name, "/", how: "passkey",
                                              gens: gens_of(name),
                                              now: Time.now - ago)[:value]
        set_cookie("sesam_session=#{value}; domain=#{HOST}; path=/; secure",
                   URI("https://#{HOST}/"))
    end
end
