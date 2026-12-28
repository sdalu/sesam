# frozen_string_literal: true

require "minitest/mock"

require "web_support"

# What a spent invitation does to each way in a user had, by the
# settings and by who issued it: reset_passkeys, reset_keys and
# reset_totp each "keep", "drop" or "drop_unless_recovery" (dropped
# for an administrator's invitation, kept for a recovery link's), and
# reset_sessions, "end" or "keep", their other sessions. An invitation
# says whether recovery issued it.
class ResetKindsTest < Minitest::Test
    include WebSupport

    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")

    # Whether alice still holds it after a reset, by the value said:
    # [by an administrator's invitation, by a recovery link].
    KEPT = { "keep" => [true, true], "drop" => [false, false],
             "drop_unless_recovery" => [false, true] }.freeze

    def test_the_defaults
        made = settings
        assert_equal %w[keep drop drop_unless_recovery end],
                     [made.reset_passkeys, made.reset_keys, made.reset_totp,
                      made.reset_sessions]
    end

    def test_another_value_is_refused
        { reset_passkeys: "drop_keep_sessions", reset_keys: "lose",
          reset_totp: "wipe", reset_sessions: "drop" }.each do |key, bad|
            error = assert_raises(Sesam::Settings::Error, key.to_s) do
                settings(key => bad)
            end
            assert_match(/\A#{key}: one of /, error.message)
        end
    end

    # Whether alice still holds what each reset setting is about.
    HOLDS = {
        reset_passkeys: -> { Sesam::Passkeys.new(@store).of("alice").any? },
        reset_keys: -> { @store.count(:user_keys, user: "alice") == 1 },
        reset_totp: -> { !Sesam::Totps.new(@store).of("alice").nil? }
    }.freeze

    # One test for each setting, value and kind of invitation.
    HOLDS.each do |key, holds|
        KEPT.each do |value, expected|
            %w[administrator recovery].zip(expected) do |kind, kept|
                define_method("test_#{key}_#{value}_by_#{kind}") do
                    @given = { second: %w[totp], totp: TOTP, key => value }
                    held!
                    invite_spent(kind == "recovery")
                    assert_equal kept, instance_exec(&holds),
                                 "#{key}: #{value}, kept by #{kind}"
                end
            end
        end
    end

    def test_reset_sessions_end_by_default
        refute sessions_kept?, "an administrator's kept the sessions"
    end

    def test_reset_sessions_end_by_recovery_too
        refute sessions_kept?(recovery: true),
               "a recovery link kept the sessions"
    end

    def test_reset_sessions_keep
        @given = { reset_sessions: "keep" }
        assert sessions_kept?, "an administrator's ended the sessions"
    end

    def test_reset_sessions_keep_by_recovery_too
        @given = { reset_sessions: "keep" }
        assert sessions_kept?(recovery: true),
               "a recovery link ended the sessions"
    end

    def test_an_invitation_says_whether_recovery_issued_it
        assert_equal false, users.invitation(users.invite("alice")).recovery
        users.uninvite("alice") # no link is issued over a given one
        token = users.invite("alice", recovery: true)
        assert_equal true, users.invitation(token).recovery
    end

    def test_a_recovery_link_is_issued_as_recovery
        @given = { recovery: true }
        @profiles["alice"] = { email: "alice@example.org" }
        call(:post, "/session/recover", { who: "alice" })
        token = @told.find { it.first == :invited }.last
        assert_equal true, users.invitation(token).recovery
    end

    private

    # alice holding a passkey and an app, besides her key (its secret,
    # @secret).
    def held!
        Sesam::Passkeys.new(@store).add("alice", id: "old", public_key: "pk",
                                                 sign_count: 0, label: "lost")
        @secret = TOTP.generate
        sealed = TOTP.seal("alice", @secret)
        Sesam::Totps.new(@store).enrol("alice", sealed)
    end

    # Spent with a code of her app where she holds one: a reset that
    # keeps it asks it (InviteSecond).
    def invite_spent(recovery)
        token = users.invite("alice", recovery:)
        totp = @secret && TOTP.code(@secret, TOTP.step)
        assert_equal 200, call(:post, "/session/invite",
                               { token:, password: "z" * 12, totp: })
    end

    # Whether alice's session, held before an invitation of the kind
    # is spent, still counts after it.
    def sessions_kept?(recovery: false)
        signed_in_as_alice
        held = held_sessions
        Time.stub(:now, Time.now + 1) { invite_spent(recovery) }
        held == users.gens("alice").sessions
    end

    def held_sessions
        signed = rack_mock_session.cookie_jar["sesam_session"]
        session.held_from({ "HTTP_COOKIE" => "sesam_session=#{signed}" })
               .sessions
    end
end
