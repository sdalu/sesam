# frozen_string_literal: true

require "minitest/mock"

require "web_support"

# What an administrator's invitation does to the passkeys and the
# sessions a user had (its policy's passkeys and sessions): passkeys
# :keep and sessions :end, the passkeys kept and the other sessions
# ended; passkeys :drop, the passkeys gone too; sessions :keep, the
# sessions kept. The passkey the invitation registers is kept in
# every case.
class ResetTest < Minitest::Test
    include WebSupport

    def setup
        super
        @client = WebAuthn::FakeClient.new(ORIGIN)
        Sesam::Passkeys.new(@store).add("alice", id: "old", public_key: "pk",
                                                 sign_count: 0, label: "lost")
    end

    def test_keep_ends_the_sessions_and_keeps_the_passkeys
        assert_equal [false, ["old"]], reset_by_password
    end

    def test_drop_ends_both
        @given = { invitation: { passkeys: :drop } }
        assert_equal [false, []], reset_by_password
    end

    def test_drop_and_sessions_kept_drops_the_passkeys_alone
        @given = { invitation: { passkeys: :drop, sessions: :keep } }
        assert_equal [true, []], reset_by_password
    end

    def test_the_passkey_the_invitation_registers_is_kept
        @given = { invitation: { passkeys: :drop } }
        token = users.invite("alice")
        call(:post, "/session/invite/challenge", { token: })
        made = @client.create(challenge: reply.dig("data", "challenge"),
                              user_verified: true)
        assert_equal 201, call(:post, "/session/invite/passkey",
                               { token:, credential: made })
        ids = Sesam::Passkeys.new(@store).of("alice").map(&:id)
        assert_equal 1, ids.size
        refute_includes ids, "old"
    end

    private

    # alice signed in, then reset by an invitation spent on a password,
    # a second on: whether her first session still counts, and the
    # passkeys she keeps.
    def reset_by_password
        signed_in_as_alice
        held = held_sessions
        travel(1) do
            token = users.invite("alice")
            call(:post, "/session/invite", { token:, password: "z" * 12 })
        end
        [held == users.gens("alice").sessions,
         Sesam::Passkeys.new(@store).of("alice").map(&:id)]
    end

    # The sessions generation the browser's session was given under.
    def held_sessions
        signed = rack_mock_session.cookie_jar["sesam_session"]
        session.held_from({ "HTTP_COOKIE" => "sesam_session=#{signed}" })
               .sessions
    end

    def travel(seconds, &)
        later = Time.now + seconds
        Time.stub(:now, later, &)
    end
end
