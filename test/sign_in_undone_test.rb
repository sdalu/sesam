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

    private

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
