# frozen_string_literal: true

require "minitest/mock"

require "web_support"

# What a spent invitation does to each way in a user had, by the
# policy of who issued it (Settings#policy): an administrator's
# (`invitation`) or a recovery link's (`recovery`), each field :keep
# or :drop, and `sessions`, :end or :keep, their other sessions, each
# issuer's apart. A recovery link never drops the app. An invitation
# says whether recovery issued it.
class ResetKindsTest < Minitest::Test
    include WebSupport

    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")

    # Each issuer's policy, and whether its invitation is a recovery
    # link.
    ISSUERS = { "administrator" => [:invitation, false],
                "recovery" => [:recovery, true] }.freeze

    # Whether alice still holds what each field is about.
    HOLDS = {
        passkeys: -> { Sesam::Passkeys.new(@store).of("alice").any? },
        keys: -> { @store.count(:user_keys, user: "alice") == 1 },
        totp: -> { !Sesam::Totps.new(@store).of("alice").nil? }
    }.freeze

    # One test for each field, value and issuer (a link has no totp).
    HOLDS.each do |field, holds|
        ISSUERS.each do |kind, (issuer, recovery)|
            next if recovery && field == :totp
            %i[keep drop].each do |value|
                define_method("test_#{field}_#{value}_by_#{kind}") do
                    given(issuer => { field => value })
                    held!
                    invite_spent(recovery)
                    assert_equal value == :keep, instance_exec(&holds),
                                 "#{field}: #{value}, by #{kind}"
                end
            end
        end
    end

    def test_a_recovery_link_keeps_the_app
        given
        held!
        invite_spent(true)
        assert instance_exec(&HOLDS[:totp]), "a recovery link dropped the app"
    end

    def test_sessions_end_by_both
        given
        refute sessions_kept?, "an administrator's kept the sessions"
        refute sessions_kept?(recovery: true),
               "a recovery link kept the sessions"
    end

    def test_sessions_kept_by_an_administrator_alone
        given(invitation: { sessions: :keep })
        assert sessions_kept?, "an administrator's ended the sessions"
        refute sessions_kept?(recovery: true),
               "a recovery link kept the sessions"
    end

    def test_sessions_kept_by_a_recovery_link_alone
        given(recovery: { sessions: :keep })
        refute sessions_kept?, "an administrator's kept the sessions"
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
        @given = { recovery: {} }
        @profiles["alice"] = { email: "alice@example.org" }
        call(:post, "/session/recover", { who: "alice" })
        token = @told.find { it.first == :invited }.last
        assert_equal true, users.invitation(token).recovery
    end

    private

    # An app asked second and recovery on, `policies` laid over the
    # suite's.
    def given(**policies)
        @given = { second: %w[totp], totp: TOTP, recovery: {}, **policies }
    end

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
        signed = rack_mock_session.cookie_jar["__Host-sesam_session"]
        env = { "HTTP_COOKIE" => "__Host-sesam_session=#{signed}" }
        session.held_from(env, "/").sessions
    end
end
