# frozen_string_literal: true

require "front_rules"
require "rack/builder"
require "sesam/web/rack_middleware"
require "sesam/web/roda_plugin"
require "sesam/web/sinatra_extension"

# What sesam cannot answer as the application's code made it is a
# programming error, Sesam::Web::AnswerError, never a refusal: a
# renderer writing through its Context (a sign-in), and a refusal its
# refusal's renderer raises. Raised, it leaves the front, so that no
# answer, and no session cookie, is sent. Each front's test class
# includes it and builds (#built) an application with the Replies
# `@replies` names, answering:
#
#   GET /secret     its caller's user (api.user!): the LAN refused
#   GET /answered   api.answer({})
#   GET /committed  the same, inside a transaction of the store's
#                   (AnswerErrors.committed)
module AnswerErrors
    include FrontCalls

    # `api`'s answer made inside a transaction of its store's: a write
    # its renderer makes would wait for the commit, past the seal.
    def self.committed(api)
        api.settings.store { |store| store.transaction { api.answer({}) } }
    end

    # A renderer signing its caller in as alice, then rendering.
    class Signing < Sesam::Web::Replies
        def answer(ctx, data)
            Signing.signed!(ctx.api)
            super
        end

        def refusal(ctx, failed)
            Signing.signed!(ctx.api)
            super
        end

        # Whoever the caller is, admitted or not.
        def self.signed!(api) = api.sign_in("alice", how: "as", by: "bob")
    end

    # A refusal's renderer refusing in its turn.
    class Refusing < Sesam::Web::Replies
        def refusal(ctx, _) = ctx.api.refuse(422, :credential_missing)
    end

    def test_a_refusal_s_renderer_writing_is_an_answer_error
        @replies = Signing.new
        assert_answer_error("refusal") { call("GET", "/secret", peer: LAN) }
    end

    # The refusal of one of sesam's routes (the gate's 401) alike.
    def test_a_sesam_route_s_refusal_renderer_writing_is_an_answer_error
        @replies = Signing.new
        assert_answer_error("refusal") { call("GET", "/session") }
    end

    def test_an_answer_s_renderer_writing_is_an_answer_error
        @replies = Signing.new
        assert_answer_error("answer") { call("GET", "/answered", peer: LAN) }
    end

    # A sign-in the renderer makes inside an open transaction is one
    # all the same, though its cookie waits for the commit.
    def test_a_renderer_s_write_waiting_for_a_commit_is_an_answer_error
        @replies = Signing.new
        assert_answer_error("answer") { call("GET", "/committed", peer: LAN) }
    end

    def test_a_refusal_raised_rendering_a_refusal_is_an_answer_error
        @replies = Refusing.new
        assert_answer_error("refusal") { call("GET", "/secret", peer: LAN) }
    end

    private

    # The block raising AnswerError naming the renderer `name`.
    def assert_answer_error(name, &)
        error = assert_raises(Sesam::Web::AnswerError, &)
        assert_match(/replies' #{name}/, error.message)
    end
end

# AnswerErrors on Sinatra, its errors raised (raise_errors).
class SinatraAnswerErrorTest < Minitest::Test
    include AnswerErrors

    def self.application
        Class.new(Sinatra::Base) do
            register Sesam::Web::SinatraExtension
            set :host_authorization, { permitted_hosts: [] }
            set :show_exceptions, false
            set :raise_errors, true
            get("/secret") { sesam.user! }
            get("/answered") { sesam.answer({}) }
            get("/committed") { AnswerErrors.committed(sesam) }
        end
    end

    private

    def built(given, _)
        Sesam::Web::SinatraExtension.bind(SinatraAnswerErrorTest.application,
                                          settings: given, replies: @replies)
    end
end

# AnswerErrors on bare Rack, and a close sesam runs refusing:
#
#   GET /bodiless   a 204 whose body's close refuses
class RackAnswerErrorTest < Minitest::Test
    include AnswerErrors

    # An answer with no body, disposed of before the writes are, whose
    # close refuses: no refusal sesam answers in place of it.
    def test_a_bodiless_answer_s_close_refusing_is_an_answer_error
        @replies = Sesam::Web::Replies.new
        error = assert_raises(Sesam::Web::AnswerError) do
            call("GET", "/bodiless", peer: LAN)
        end
        assert_match(/close refused \(user_required\)/, error.message)
    end

    def self.routed(env)
        api = env.fetch(Sesam::Web::RackMiddleware::API)
        case env["PATH_INFO"]
        when "/answered" then [200, {}, [api.answer({})]]
        when "/committed" then [200, {}, [AnswerErrors.committed(api)]]
        when "/bodiless" then [204, {}, Rack::BodyProxy.new([]) { api.user! }]
        else api.user!
        end
    end

    private

    def built(given, _)
        replies = @replies
        Rack::Builder.new do
            use(Sesam::Web::RackMiddleware, settings: given, replies:)
            run ->(env) { RackAnswerErrorTest.routed(env) }
        end.to_app
    end
end

# AnswerErrors on Roda, no error_handler loaded.
class RodaAnswerErrorTest < Minitest::Test
    include AnswerErrors

    private

    def built(given, _)
        klass = Class.new(Roda)
        klass.plugin Sesam::Web::RodaPlugin, settings: given, replies: @replies
        klass.route do |r|
            r.get("secret") { r.sesam.user! }
            r.get("answered") { r.sesam.answer({}) }
            r.get("committed") { AnswerErrors.committed(r.sesam) }
        end
        klass.freeze
    end
end
