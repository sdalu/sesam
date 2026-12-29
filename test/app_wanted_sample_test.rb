# frozen_string_literal: true

require "web_support"

# docs/hooks.md's sample wanting an app of everyone (An app wanted of
# everyone), run as it is written: a user signs in with none, is held
# at the application's page enrolling one, and reaches its routes once
# it is kept.
class AppWantedSampleTest < Minitest::Test
    include WebSupport

    GUIDE = File.read(File.expand_path("../docs/hooks.md", __dir__))
    SAMPLE = GUIDE[/^### An app wanted of everyone\n.*?^```ruby\n(.*?)^```/m, 1]

    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")

    def app
        @app ||= super.tap do |built|
            built.class_eval(SAMPLE, "docs/hooks.md")
            built.get("/enrol") { "scan it" }
        end
    end

    def test_a_user_with_no_app_is_held_until_one_is_kept
        @given = { second: %w[totp], totp: TOTP }
        assert_equal 200, signed_in_as_alice
        assert_held
        enrolled
        assert_equal 202, signed_in_as_alice
        assert_equal 200, call(:get, "/secret")
    end

    private

    # Her application's routes answering alice by its page alone.
    def assert_held
        assert_equal 302, call(:get, "/secret")
        assert_equal "/enrol", URI(last_response["location"]).path
        assert_equal 200, call(:get, "/enrol")
    end

    def enrolled
        sealed = TOTP.seal("alice", TOTP.generate)
        Sesam::Totps.new(@store).enrol("alice", sealed)
    end
end
