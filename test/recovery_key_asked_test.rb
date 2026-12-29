# frozen_string_literal: true

require "totp_held"

# Where a second step asks a passkey (Settings#second), a recovery link
# spent on a password asks an assertion of the one its user holds, a
# security key included, as it asks the app's code (InviteSecond): each
# kind held, all in one body. The assertion has its challenge (POST
# /session/invite/key/challenge, the link's token) and its field (`key`)
# of its own, apart from the passkey a spend registers (`credential`).
# A wrong one is refused and counted by the invitation, as a wrong code
# is; a user holding no key spends the link with the password alone.
class RecoveryKeyAskedTest < Minitest::Test
    include TotpHeld

    def setup
        super
        @given = { recovery: {}, second: %w[passkey totp], totp: TOTP }
        @key = WebAuthn::FakeClient.new(ORIGIN)
    end

    def test_a_key_and_app_holder_needs_the_key
        key_of_alice
        token = users.invite("alice", recovery: true)
        assert_equal 403, spent(token, totp: code)
        assert_equal %w[confirmation_required key],
                     reply.values_at("code", "field")
        assert_equal 200, spent(token, totp: code, key: asserted(token))
    end

    def test_a_key_and_app_holder_needs_the_code
        key_of_alice
        token = users.invite("alice", recovery: true)
        assert_equal 403, spent(token, key: asserted(token))
        assert_equal %w[confirmation_required totp],
                     reply.values_at("code", "field")
        refute_nil users.invitation(token), "spent on one proof of two"
    end

    def test_the_check_says_the_key_is_asked
        key_of_alice
        call(:post, "/session/invite/check",
             { token: users.invite("alice", recovery: true) })
        assert_equal %w[passkey totp], reply.dig("data", "second")
    end

    # Counted as a wrong code is: the fifth withdraws the invitation.
    def test_wrong_assertions_are_refused_and_counted
        key_of_alice
        token = users.invite("alice", recovery: true)
        5.times do
            assert_equal 403, spent(token, totp: code,
                                           key: asserted(token, stranger))
            assert_equal "second_refused", reply["code"]
        end
        assert_nil users.invitation(token), "the invitation is still open"
    end

    # A refused assertion spends its challenge: its cookie, saved, does
    # not try again.
    def test_a_refused_assertion_spends_its_challenge
        key_of_alice
        token = users.invite("alice", recovery: true)
        challenge = key_challenge(token)
        held = ceremony_cookie
        spent(token, totp: code, key: stranger.get(challenge:))
        replayed(held)
        assert_equal [422, "ceremony_closed"],
                     [spent(token, totp: code, key: @key.get(challenge:)),
                      reply["code"]]
    end

    # A right assertion beside a wrong code spends its challenge too:
    # the spend rolled back, its cookie, saved, does not try again.
    def test_a_right_key_beside_a_wrong_code_spends_its_challenge
        key_of_alice
        token = users.invite("alice", recovery: true)
        challenge = key_challenge(token)
        held = ceremony_cookie
        assertion = @key.get(challenge:)
        assert_equal [403, "second_refused"],
                     refused(token, totp: wrong, key: assertion)
        replayed(held)
        assert_equal [422, "ceremony_closed"],
                     refused(token, totp: code, key: assertion)
    end

    def test_a_user_holding_no_key_spends_with_the_code_alone
        token = users.invite("alice", recovery: true)
        assert_equal 200, spent(token, totp: code)
    end

    def test_a_user_holding_neither_spends_with_the_password_alone
        token = users.invite("bruno", recovery: true)
        assert_equal 200, spent(token)
    end

    def test_no_challenge_where_no_key_is_asked
        token = users.invite("alice", recovery: true)
        assert_equal 403, call(:post, "/session/invite/key/challenge",
                               { token: })
        assert_equal "passkey_none", reply["code"]
    end

    def test_an_administrator_s_invitation_asks_no_key
        key_of_alice
        assert_equal 200, spent(users.invite("alice"))
    end

    private

    # A security key of alice's, @key's, registered as a registration
    # keeps it.
    def key_of_alice
        passkey = Sesam::Passkey.new(ORIGIN)
        keys = Sesam::Passkeys.new(@store)
        options = passkey.registration_for("alice", keys, discoverable: false)
        made = @key.create(challenge: options.challenge, user_verified: true)
        passkey.register!("alice", made, options.challenge, keys,
                          label: nil, discoverable: false)
    end

    # A client holding a credential of no user's here.
    def stranger
        @stranger ||= WebAuthn::FakeClient.new(ORIGIN).tap do |client|
            client.create(challenge: "eHh4eHh4")
        end
    end

    def spent(token, **given)
        call(:post, "/session/invite", { token:, password: "z" * 12,
                                         **given })
    end

    # The spend's status and the code it says.
    def refused(token, **given) = [spent(token, **given), reply["code"]]

    # The link's key challenge asked: its challenge.
    def key_challenge(token)
        assert_equal 200, call(:post, "/session/invite/key/challenge",
                               { token: })
        reply.dig("data", "challenge")
    end

    # The ceremony's cookie the last response set.
    def ceremony_cookie
        last_response.headers["set-cookie"][/__Host-sesam_ceremony=[^;]+/]
    end

    # `cookie`, saved, sent again.
    def replayed(cookie) = set_cookie(cookie, URI("https://#{HOST}/"))

    # `client`'s assertion over the link's key challenge.
    def asserted(token, client = @key)
        client.get(challenge: key_challenge(token))
    end
end
