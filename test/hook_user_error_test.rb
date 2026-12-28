# frozen_string_literal: true

require "web_support"

# A Users::Error a hook or the renderer (Replies) raises is the
# application's own failure, raised as any other of its failures is:
# sesam translates only those of its own store operations (a user
# removed meanwhile, a password refused), never the application's,
# which a translation would answer as a refusal naming another user
# (a changed hook's, as a 422) or as what the route acts for closed
# (a profile hook's or a renderer's, as a 404).
class HookUserErrorTest < Minitest::Test
    include WebSupport

    NEW = "a new password, long enough"

    # A renderer whose answer raises a Users::Error user_unknown naming
    # bruno.
    RAISING = Class.new(Sesam::Web::Replies) do
        def answer(*)
            raise Sesam::Users::Error.new(:user_unknown, name: "bruno")
        end
    end

    def test_a_changed_hook_s_user_unknown_is_raised
        changing_raises(:user_unknown)
    end

    def test_a_changed_hook_s_user_exists_is_raised
        changing_raises(:user_exists)
    end

    # On a route acting for an invitation, where a user removed
    # meanwhile closes it (404 invitation_closed).
    def test_a_profile_hook_s_error_is_raised
        token = users.invite("alice")
        raising(:profile, :user_unknown)
        assert_hook_error(:user_unknown) do
            call(:post, "/session/invite/check", { token: })
        end
        signed_in_as_alice
        assert_hook_error(:user_unknown) { call(:get, "/session") }
    end

    # The renderer's answer on a route acting for an invitation, and
    # on one acting for its caller alone.
    def test_a_renderer_s_error_is_raised
        token = users.invite("alice")
        app.set :test_replies, RAISING
        assert_hook_error(:user_unknown) do
            call(:post, "/session/invite/check", { token: })
        end
        assert_hook_error(:user_unknown) do
            call(:get, "/session", peer: LAN)
        end
    end

    private

    # A password change whose changed hook raises `code`.
    def changing_raises(code)
        signed_in_as_alice
        raising(:changed, code)
        assert_hook_error(code) do
            call(:put, "/session/password",
                 { current: PASSWORD, password: NEW })
        end
    end

    # Hook `name` raising a Users::Error `code` naming bruno, a user of
    # the application's other than the caller.
    def raising(name, code)
        hooks.define_method(name) do |*|
            raise Sesam::Users::Error.new(code, name: "bruno")
        end
    end

    def assert_hook_error(code, &)
        error = assert_raises(Sesam::Users::Error,
                              "the hook's error answered as a refusal", &)
        assert_equal [code, "bruno"],
                     [error.said.code, error.said.values[:name]]
    end
end
