# frozen_string_literal: true

require "test_helper"

require "passkey_answers"
require "sesam/passkey"
# fake_client reaches for Forwardable without requiring it.
require "forwardable"
require "webauthn/fake_client"

# A failure of sesam's own code while an assertion is verified (the
# lookup the gem calls back for, the checks on the record found) is
# raised as it was, never taken for an answer the gem cannot read: a
# bug surfaces rather than passing as a refused passkey.
class PasskeyOwnBugTest < Minitest::Test
    ORIGIN = "https://app.example.org"

    # Passkeys whose record found raises `raising` when asked whether it
    # is discoverable, as a bug of sesam's would.
    class Buggy < Sesam::Passkeys
        attr_writer :raising

        def find(name, id)
            found = super
            raising = @raising
            return found unless raising && found
            Class.new(Struct.new(*found.to_h.keys)) do
                define_method(:discoverable) { raise raising, "a bug" }
            end.new(*found.to_h.values)
        end
    end

    def setup
        store = TestStore.fresh
        Sesam::Users.new(store).add("alice")
        @keys = Buggy.new(store)
        @passkey = Sesam::Passkey.new(ORIGIN)
        @client = WebAuthn::FakeClient.new(ORIGIN)
        options = @passkey.registration_for("alice", @keys)
        made = @client.create(challenge: options.challenge, user_verified: true)
        @passkey.register!("alice", made, options.challenge, @keys,
                           label: "phone")
    end

    def test_a_bug_of_sesam_s_surfaces
        [NoMethodError, TypeError, RuntimeError, ArgumentError].each do |bug|
            @keys.raising = bug
            assert_raises(bug, "#{bug} passed as a refused passkey") do
                sign_in
            end
        end
    end

    def test_without_the_bug_the_assertion_passes
        assert_equal "alice", sign_in
    end

    private

    def sign_in
        options = @passkey.authentication
        got = @client.get(challenge: options.challenge,
                          user_handle: PasskeyAnswers.handle("alice"),
                          user_verified: true)
        @passkey.authenticate!(got, options.challenge, @keys, stored: true)
    end
end
