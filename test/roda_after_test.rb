# frozen_string_literal: true

require "roda_support"

# What Roda's after hooks do around sesam's answers: a HEAD sesam
# answers is no empty answer for status_handler nor
# class_level_routing to replace, an after hook's r.sesam is the
# request's one Api, and a Refused raised after the tree (an after
# hook, a class_level_routing route) is answered as sesam's refusal,
# whatever classes error_handler rescues.
class RodaAfterTest < Minitest::Test
    include RodaSupport

    # A HEAD of sesam's route and a HEAD the gate refuses keep their
    # GET's status and headers: no-store, WWW-Authenticate.
    def test_a_head_is_not_replaced_by_status_handler
        handled = app do
            plugin :status_handler
            status_handler(200) { "" }
            status_handler(401) { "" }
        end
        assert_head_as_get(handled, "/session", peer: LAN)
        assert_head_as_get(handled, "/secret")
    end

    # A 404 of sesam's (passkeys off) stays one on HEAD.
    def test_a_head_is_not_routed_again_by_class_level_routing
        routed = app do
            plugin :class_level_routing
            on { "class level" }
        end
        assert_head_as_get(routed, "/passkeys",
                           "HTTP_COOKIE" => signed_in(routed))
    end

    def test_an_after_hook_s_r_sesam_is_the_renderer_s_api
        seen = []
        klass = rendering(seen)
        klass.after { |_| seen << request.sesam }
        assert_equal 200, call(klass, "GET", "/session", peer: LAN).status
        assert_equal 2, seen.size
        assert seen.first.equal?(seen.last), "two Apis for one request"
    end

    def test_a_refusal_in_an_after_hook_is_sesam_s
        assert_after_refused { nil }
        assert_after_refused { plugin(:error_handler) { "handled" } }
        assert_after_refused do
            plugin(:error_handler, classes: [IOError]) { "handled" }
        end
    end

    # An after hook refusing the answer error_handler made of an
    # exception (run on it alone: the first run, on no answer, passes)
    # is answered as sesam's refusal, never logged and passed over.
    def test_a_refusal_in_an_after_hook_on_error_handler_s_answer_is_sesam_s
        klass = app { plugin(:error_handler) { "handled #{it.class}" } }
        klass.plugin :hooks
        klass.after { |answer| request.sesam.user! if answer }
        errors = StringIO.new
        got = call(klass, "GET", "/broken", peer: LAN,
                                            "rack.errors" => errors)
        assert_equal [403, "user_required"], said(got)
        assert_empty errors.string
    end

    def test_a_refusal_in_a_class_level_route_is_sesam_s
        routed = app do
            plugin :class_level_routing
            get("nowhere") { request.sesam.user! }
        end
        assert_equal [403, "user_required"],
                     said(call(routed, "GET", "/nowhere", peer: LAN))
    end

    # An after hook writing its cache policy, a header of its own and
    # another status over every answer changes none of sesam's: its
    # route's, the gate's refusal and one the tree raised reach the
    # client as sesam made them; the application's own answer takes
    # them.
    def test_an_after_hook_leaves_sesam_s_answers_whole
        klass = rewriting
        assert_whole(klass, 200, "/session", peer: LAN)
        assert_whole(klass, 401, "/secret")
        assert_whole(klass, 403, "/secret", peer: LAN)
        got = call(klass, "GET", "/api", "HTTP_COOKIE" => signed_in(klass))
        assert_equal [299, "public", "1"],
                     [got.status, got.headers["cache-control"],
                      got.headers["x-after"]]
    end

    private

    # The application, an after hook rewriting every answer's status,
    # cache policy and a header of its own.
    def rewriting
        klass = app
        klass.plugin :hooks
        klass.after do |answer|
            answer[0] = 299
            answer[1]["cache-control"] = "public"
            answer[1]["x-after"] = "1"
        end
        klass
    end

    # `path` answered by `klass` at `status`, no-store, no header of the
    # after hook's.
    def assert_whole(klass, status, path, **given)
        got = call(klass, "GET", path, **given)
        assert_equal [status, "no-store", nil],
                     [got.status, got.headers["cache-control"],
                      got.headers["x-after"]]
    end

    # HEAD `path` answered as its GET, with no body.
    def assert_head_as_get(klass, path, **given)
        get = call(klass, "GET", path, **given)
        head = call(klass, "HEAD", path, **given)
        assert_equal [get.status, get.headers.to_h],
                     [head.status, head.headers.to_h]
        assert_equal "", head.body
    end

    # An after hook asking a user of a caller from the LAN, the block
    # run on the class first, answered as sesam's 403.
    def assert_after_refused(&)
        klass = app(&)
        klass.plugin :hooks
        klass.after { |_| request.sesam.user! }
        assert_equal [403, "user_required"],
                     said(call(klass, "GET", "/api", peer: LAN))
    end

    # The application, with after hooks, its renderer writing down in
    # `seen` the Api it renders each answer for.
    def rendering(seen)
        klass = Class.new(Roda)
        klass.plugin Sesam::Web::RodaPlugin, settings:,
                                             replies: replies(seen)
        klass.plugin :hooks
        tree(klass)
    end

    def replies(seen)
        Class.new(Sesam::Web::Replies) do
            define_method(:answer) do |ctx, data|
                seen << ctx.api
                super(ctx, data)
            end
        end.new
    end
end
