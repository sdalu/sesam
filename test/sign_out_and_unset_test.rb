# frozen_string_literal: true

require "web_support"

# Signing out reads nothing it does not use: the cookie is dropped
# without its caller looked up, so no store is opened. And an
# application bound with no Settings is told so, by name, when it is
# bound (Endpoint), not by a NoMethodError.
class SignOutAndUnsetTest < Minitest::Test
    include WebSupport

    # The suite's settings, counting each time the store is opened;
    # recovery on, so that binding again before each call
    # (WebSupport#call) is seen to open none: what is counted is the
    # request's.
    def app
        @app ||= TestApp.build(settings(store: counting, recovery: {}),
                               @told, @profiles)
    end

    def counting
        @opened = 0
        lambda do |&block|
            @opened += 1
            block.call(@store)
        end
    end

    def test_signing_out_opens_no_store
        app
        env = cookie_env("alice")
        @opened = 0
        assert_equal 200, call(:delete, "/session", **env)
        assert_equal 0, @opened, "signing out looked its caller up"
    end

    def test_an_application_without_its_settings_is_told
        @app = TestApp.plain(settings, @told, @profiles)
        failed = assert_raises(Sesam::Web::BindError) do
            Sesam::Web::SinatraExtension.bind(@app, settings: nil)
        end
        assert_match(/settings: is a Sesam::Settings/, failed.message,
                     "the setting is named")
    end
end
