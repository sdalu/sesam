# frozen_string_literal: true

require "three_fronts"

# A request of the application's that signs someone in then fails, its
# sessions kept in the store (own_sessions): no cookie leaves, so the
# browser's own session goes on, and none is left that nobody holds.
class SignInUndoneTest < Minitest::Test
    include ThreeFronts

    class Failed < StandardError; end

    FAILING = {
        refused: ->(api, _way) { api.refuse(403, :user_required) },
        raised: ->(*) { raise Failed }
    }.freeze

    FAILING.each do |name, failing|
        define_method("test_one_#{name}_leaves_the_browser_as_it_was") do
            route = lambda do |api, env, way|
                next [200, {}, ["ok"]] unless env["PATH_INFO"] == "/failing"
                api.sign_in("alice", how: "as", by: "x")
                failing.call(api, way)
            end
            on_fronts(route, own_sessions: true) { left_as_it_was(it) }
        end
    end

    # sesam's own sign-in, its answer made, that an after hook of Roda's
    # then refuses.
    def test_one_an_after_hook_refuses_leaves_the_browser_as_it_was
        setup
        @app = refusing_after(settings(own_sessions: true))
        cookie = { "HTTP_COOKIE" => signed_in[/\A[^;]*/] }
        before = @store.all(:user_sessions)
        got = call("POST", "/session/password",
                   { name: "alice", password: PASSWORD },
                   "HTTP_X_REFUSED" => "1", **cookie)
        assert_equal [403, nil], [got.status, got["set-cookie"]]
        assert_equal before, @store.all(:user_sessions)
        assert_equal 200, call("GET", "/", **cookie).status
    end

    private

    def refusing_after(settings)
        app = Class.new(Roda)
        app.plugin(:hooks)
        app.plugin(Sesam::Web::RodaPlugin, settings:)
        app.after do
            request.sesam.refuse(403, :user_required) if env["HTTP_X_REFUSED"]
        end
        app.route { |r| r.halt [200, {}, ["ok"]] }
        app.freeze.app
    end

    def left_as_it_was(front)
        cookie = { "HTTP_COOKIE" => signed_in[/\A[^;]*/] }
        before = @store.all(:user_sessions).map { it[:id] }
        begin
            assert_nil call("POST", "/failing", {}, **cookie)["set-cookie"]
        rescue Failed
            nil
        end
        assert_equal before, @store.all(:user_sessions).map { it[:id] }, front
        assert_equal 200, call("GET", "/", **cookie).status, front
    end
end
