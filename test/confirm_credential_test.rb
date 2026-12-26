# frozen_string_literal: true

require "web_support"

# Wrong proofs at a confirmation counted by the credential that gave
# them too (the session's moment, or a key): whoever holds one session
# or key left somewhere gets five guesses a window, whatever addresses
# they send them from; another session of the same user is not held up.
# And what confirms by default is what a user set up as strongest: a
# password before an app.
class ConfirmCredentialTest < Minitest::Test
    include WebSupport

    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")
    PEERS = (1..7).map { "203.0.113.#{it}" }.freeze

    def setup
        super
        @given = { proofs: %w[totp], totp: TOTP }
    end

    def test_one_session_guesses_five_times_whatever_its_addresses
        enrolled("bruno")
        stolen = held("bruno", ago: 0)
        PEERS.first(5).each { confirm("000000", PEERS.index(it), stolen) }
        assert_equal 403, last_response.status
        assert_equal 429, confirm("000000", 5, stolen),
                     "a sixth guess from a sixth address was let through"
    end

    # The count is the credential's, not the name's: another session
    # of the owner's confirms.
    def test_another_session_of_the_owner_is_not_held_up
        secret = enrolled("bruno")
        stolen = held("bruno", ago: 0)
        PEERS.first(5).each { confirm("000000", PEERS.index(it), stolen) }
        own = held("bruno", ago: 1)
        assert_equal 200, confirm(TOTP.code(secret, TOTP.step), 6, own),
                     "the owner's other session was held up"
    end

    def test_a_password_user_with_an_app_confirms_by_the_password
        enrolled("alice")
        users.password!("alice", PASSWORD)
        call(:get, "/session", **held("alice", ago: 0))
        assert_equal ["password"], reply.dig("data", "confirm"),
                     "an app is asked of a password user"
    end

    # A right password forgets the name's failures from here, so that
    # signing in goes on; the session's own count stays for the window.
    def test_a_right_password_forgets_the_name_s_failures_not_the_session_s
        signed_in_as_alice
        4.times { confirm_by_password("not the password") }
        assert_equal 200, confirm_by_password(PASSWORD)
        assert_equal 403, confirm_by_password("not the password")
        assert_equal 429, confirm_by_password(PASSWORD),
                     "the session's count was forgotten"
        3.times { sign_in("not the password") }
        assert_equal 200, sign_in(PASSWORD), "the name's count was kept"
    end

    private

    def confirm_by_password(current) = call(:post, "/confirm", { current: })

    def sign_in(password)
        call(:post, "/session/password", { name: "alice", password: })
    end

    # `name`'s app enrolled: its secret.
    def enrolled(name)
        secret = TOTP.generate
        Sesam::Totps.new(@store).enrol(name, TOTP.seal(name, secret))
        secret
    end

    def confirm(totp, peer, headers)
        call(:post, "/confirm", { totp: }, peer: PEERS.fetch(peer), **headers)
    end

    # The cookie of a session of `name`'s by passkey, given `ago`
    # seconds ago.
    def held(name, ago:)
        clear_cookies
        @store.update(:users, { sessions_since: 0 }, name:)
        value = session.cookie_for(name, "/", how: "passkey",
                                              now: Time.now - ago)[:value]
        { "HTTP_COOKIE" => "sesam_session=#{value}" }
    end
end
