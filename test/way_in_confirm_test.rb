# frozen_string_literal: true

require "totp_held"

# Removing a second proof asks that proof: an app is removed by a code
# of its own, not the password a guesser may hold, its device lost
# being an administrator's invitation (sesam_confirm_by told the
# change's purpose). And a way in is changed by a session, never by a
# key: a key left in a script must not move the account's way back in.
class WayInConfirmTest < Minitest::Test
    include TotpHeld

    KEY = { "HTTP_AUTHORIZATION" => "Bearer #{ALICE}" }.freeze
    CURRENT = { current: PASSWORD }.freeze

    def setup
        super
        users.password!("alice", PASSWORD)
    end

    def test_an_app_is_not_removed_by_the_password
        signed_in
        assert_equal 403, call(:delete, "/totp", CURRENT)
        assert_equal ["confirmation_required", { "by" => "totp" }],
                     reply.values_at("code", "values"),
                     "the app was removable by the password"
        refute_nil Sesam::Totps.new(@store).of("alice")
    end

    def test_an_app_is_removed_by_its_code
        signed_in
        assert_equal 200, call(:delete, "/totp", { totp: code(1) })
        assert_nil Sesam::Totps.new(@store).of("alice")
    end

    def test_the_hook_is_told_the_purpose
        told = []
        app.define_method(:sesam_confirm_by) do |_name, usable, purpose|
            told << purpose
            usable
        end
        signed_in
        call(:put, "/session/password", { **CURRENT, password: "n" * 12 })
        assert_includes told, :password_set
    end

    # A way in added is confirmed for its own purpose, which the
    # application may ask more of than of its own changes.
    def test_the_hook_is_told_a_passkey_added
        told = purposes_told
        signed_in
        assert_equal 200, call(:post, "/passkeys/challenge", CURRENT)
        assert_equal [:passkey_added], told, "not told :passkey_added"
    end

    def test_the_hook_is_told_an_app_added
        told = purposes_told
        signed_in
        Sesam::Totps.new(@store).remove("alice")
        assert_equal 200, call(:post, "/totp/secret", CURRENT)
        assert_equal [:totp_added], told, "not told :totp_added"
    end

    # Every route changing a way in refuses a key, the password given.
    ROUTES = [[:put, "/session/password", { password: "n" * 12 }],
              [:post, "/passkeys/challenge", {}], [:post, "/passkeys", {}],
              [:delete, "/passkeys/some", {}], [:post, "/totp/secret", {}],
              [:post, "/totp", {}], [:delete, "/totp", {}]].freeze

    ROUTES.each do |verb, path, body|
        define_method("test_a_key_is_refused_at_#{verb}_#{path}") do
            assert_equal 403, call(verb, path, { **CURRENT, **body }, **KEY)
            assert_equal "session_required", reply["code"],
                         "a key reached #{verb} #{path}"
        end
    end

    private

    # The purposes sesam_confirm_by is told from here, the password
    # confirming each.
    def purposes_told
        told = []
        app.define_method(:sesam_confirm_by) do |_name, usable, purpose|
            told << purpose
            usable & %w[password]
        end
        told
    end

    # alice signed in by her password and her app (this step's code
    # spent).
    def signed_in
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        call(:post, "/session/second",
             { pending: reply.dig("data", "pending"), totp: code })
    end
end
