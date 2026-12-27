# frozen_string_literal: true

require "totp_held"

# A change of a way in made through the core (an administrator's
# Users#password!, Passkeys#clear, ...) renews the user's ways
# generation and withdraws their recovery links in its own
# transaction, whoever calls it: what waits between two calls (a
# second step, a ceremony) closes, and a change proved before it is
# refused rather than kept over it.
class CoreWaysChangeTest < Minitest::Test
    include TotpHeld

    NEW = "a new password from the admin"

    # The throttle, running `race` (once) as a proof checked is
    # released: between a change's check and its commit.
    class Racing < Sesam::Throttle
        attr_accessor :race

        def release!(*)
            race&.call
            self.race = nil
            super
        end
    end

    def test_a_second_step_pending_closes_on_an_administrator_s_password
        users.password!("alice", PASSWORD)
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        pending = reply.dig("data", "pending")
        users.password!("alice", NEW)
        refute_equal 200, call(:post, "/session/second",
                               { pending:, totp: code }),
                     "the second step outlived the administrator's password"
    end

    def test_a_change_proved_before_an_administrator_s_password_is_refused
        @given = @given.merge(throttle: (racing = Racing.new(window: 900)))
        signed_in
        racing.race = -> { users.password!("alice", NEW) }
        status = call(:put, "/session/password",
                      { current: PASSWORD, password: "n" * 12 })
        assert_equal [409, "change_conflict"], [status, reply["code"]],
                     "a change kept over the administrator's password"
        assert users.password_match?("alice", NEW), "the reset was lost"
    end

    def test_an_administrator_s_clear_closes_a_ceremony_begun
        keys = Sesam::Passkeys.new(@store)
        keys.add("alice", id: "kept", public_key: "pk", sign_count: 0,
                          label: "old")
        signed_in
        made = begun
        keys.clear("alice")
        refute_equal 201, call(:post, "/passkeys", { credential: made }),
                     "the ceremony outlived the administrator's clear"
    end

    WRITES = {
        password: ->(store) { Sesam::Users.new(store).password!("alice", NEW) },
        unpassword: ->(store) { Sesam::Users.new(store).unpassword!("alice") },
        passkey_added: lambda { |store|
            Sesam::Passkeys.new(store).add("alice", id: "new",
                                                    public_key: "pk",
                                                    sign_count: 0, label: "x")
        },
        passkeys_cleared: lambda { |store|
            Sesam::Passkeys.new(store).clear("alice")
        },
        passkey_removed: lambda { |store|
            Sesam::Passkeys.new(store).remove("alice", "kept")
        },
        totp_enrolled: lambda { |store|
            Sesam::Totps.new(store).remove("alice")
            Sesam::Totps.new(store).enrol("alice", "sealed")
        },
        totp_removed: ->(store) { Sesam::Totps.new(store).remove("alice") }
    }.freeze

    WRITES.each do |write, made|
        define_method(:"test_#{write}_renews_the_ways_and_withdraws_links") do
            ways_in
            before = users.gens("alice").ways
            link = users.invite("alice", recovery: true)
            made.call(@store)
            refute_equal before, users.gens("alice").ways,
                         "#{write}: the ways generation left as it was"
            assert_nil users.invitation(link),
                       "#{write}: the recovery link still opens"
        end
    end

    # Inside a Change, whose guard renewed the ways already, a core
    # write leaves them as the guard set them.
    def test_a_guarded_write_leaves_the_ways_to_its_change
        before = users.gens("alice").ways
        Sesam::Users.new(@store, guarded: true).password!("alice", NEW)
        Sesam::Passkeys.new(@store, guarded: true)
                       .add("alice", id: "new", public_key: "pk",
                                     sign_count: 0, label: "x")
        Sesam::Totps.new(@store, guarded: true).remove("alice")
        assert_equal before, users.gens("alice").ways,
                     "a guarded write renewed the ways again"
    end

    private

    # alice with a password and a passkey (`kept`) besides her app.
    def ways_in
        users.password!("alice", PASSWORD)
        Sesam::Passkeys.new(@store).add("alice", id: "kept", public_key: "pk",
                                                 sign_count: 0, label: "old")
    end

    # A register ceremony begun: the authenticator's answer.
    def begun
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        challenge = reply.dig("data", "challenge")
        WebAuthn::FakeClient.new(ORIGIN).create(challenge:, user_verified: true)
    end

    def signed_in
        users.password!("alice", PASSWORD)
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        call(:post, "/session/second", { pending: reply.dig("data", "pending"),
                                         totp: code })
    end
end
