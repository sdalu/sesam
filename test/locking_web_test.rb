# frozen_string_literal: true

require "passkey_answers"
require "web_support"

# A locked user at each door of the web's: refused as one whose proof is
# wrong, or who is not there, so that no answer says there is a lock;
# let in again by the same proofs once unlocked.
class LockingWebTest < Minitest::Test
    include WebSupport
    include PasskeyAnswers

    MAIL = "alice@example.org"

    def setup
        super
        @given = { recovery: {} }
        @profiles["alice"] = { email: MAIL }
        users.password!("alice", PASSWORD)
    end

    # As a wrong password is, by its answer, headers and reads.
    def test_a_password_is_refused_as_a_wrong_one
        users.lock!("alice")
        refusals = [["alice", PASSWORD], ["alice", "not it at all"],
                    ["zed", PASSWORD]].map { refused(*it) }
        assert_equal [403], refusals.map(&:first).uniq
        assert_equal 1, refusals.uniq.size
        users.unlock!("alice")
        assert_equal 200, sign_in("alice")
    end

    def test_a_passkey_is_refused_as_no_one_s
        @client = registered
        users.lock!("alice")
        assert_equal 403, call(:post, "/session", { credential: answered })
        assert_equal "passkey_refused", reply["code"]
        users.unlock!("alice")
        assert_equal 200, call(:post, "/session", { credential: answered })
    end

    def test_a_session_open_ends_and_stays_ended
        sign_in("alice")
        assert_equal 200, call(:get, "/session")
        users.lock!("alice")
        assert_equal 401, call(:get, "/session")
        users.unlock!("alice")
        assert_equal 401, call(:get, "/session"), "the session came back"
    end

    def test_a_key_opens_nothing_meanwhile
        bearing = { "HTTP_AUTHORIZATION" => "Bearer #{ALICE}" }
        users.lock!("alice")
        assert_equal 401, call(:get, "/secret", **bearing)
        users.unlock!("alice")
        assert_equal 200, call(:get, "/secret", **bearing)
    end

    def test_an_invitation_and_a_link_open_nothing
        call(:post, "/link/alice", {}, peer: LAN)
        link = reply.dig("data", "token")
        token = users.invite("alice")
        users.lock!("alice")
        assert_equal [404, 404],
                     [call(:post, "/session/invite",
                           { token:, password: "n" * 12 }),
                      call(:post, "/session/link", { token: link })]
    end

    # A one-shot link made while they are locked opens nothing either.
    def test_a_link_made_meanwhile_opens_nothing
        users.lock!("alice")
        call(:post, "/link/alice", {}, peer: LAN)
        assert_equal 404, call(:post, "/session/link",
                               { token: reply.dig("data", "token") })
    end

    # Answered as any ask is, and nothing mailed.
    def test_no_recovery_link_is_mailed
        users.lock!("alice")
        assert_equal 202, call(:post, "/session/recover", { who: MAIL })
        assert_equal 0, @store.count(:invites)
        refute_includes @told.map(&:first), :mailed
        users.unlock!("alice")
        call(:post, "/session/recover", { who: MAIL })
        assert_equal 1, @store.count(:invites)
    end

    # The application signing in as them hears why.
    def test_no_session_is_given_in_their_name
        users.lock!("alice")
        error = assert_raises(Sesam::Users::Error) do
            call(:post, "/as/alice", peer: LAN)
        end
        assert_equal :user_locked, error.said.code
    end

    # The device is still on the network, and no one's.
    def test_a_device_known_as_theirs_is_no_one_s
        users.address!("alice", LAN)
        assert_equal "alice", who(LAN)
        users.lock!("alice")
        assert_equal "lan:#{LAN}", who(LAN)
        users.unlock!("alice")
        assert_equal "alice", who(LAN)
    end

    private

    def sign_in(name, password = PASSWORD)
        call(:post, "/session/password", { name:, password: })
    end

    # A sign-in's status, answer and headers.
    def refused(name, password)
        sign_in(name, password)
        [last_response.status, reply, last_response.headers.to_h]
    end

    def who(peer)
        call(:get, "/secret", peer:)
        reply.dig("data", "who")
    end

    # A passkey of alice's: its client.
    def registered
        passkey = Sesam::Passkey.new(ORIGIN)
        keys = Sesam::Passkeys.new(@store)
        options = passkey.registration_for("alice", keys)
        client = WebAuthn::FakeClient.new(ORIGIN)
        made = client.create(challenge: options.challenge, user_verified: true)
        passkey.register!("alice", made, options.challenge, keys, label: nil)
        client
    end
end
