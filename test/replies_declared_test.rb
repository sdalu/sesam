# frozen_string_literal: true

require "web_support"

# How sesam renders is declared, never guessed from a name: the
# application's own `answer` or `refusal` is its own, and sesam's
# routes keep sesam's JSON; a Replies given the Endpoint (`replies:`)
# renders instead, what its class leaves out rendered by sesam's own.
# A renderer returns the media type and the body; the status is sesam's.
class RepliesDeclaredTest < Minitest::Test
    include WebSupport

    # An application's own helpers, of the same names, for its own use.
    UNRELATED = Module.new do
        def answer(_question) = "forty-two"
        def refusal(_failed) = "no"
    end

    # A declared renderer: answers as text, naming the path its
    # Context's request asked, refusals left to sesam.
    TEXT = Class.new(Sesam::Web::Replies) do
        def answer(ctx, data)
            ["text/plain", "text:#{ctx.request.path_info}:#{data.to_json}"]
        end
    end

    def test_an_application_s_own_answer_is_not_sesam_s
        app.helpers UNRELATED
        assert_equal 200, call(:get, "/session", peer: LAN)
        assert_equal "lan:#{LAN}", reply.dig("data", "name"),
                     "sesam answered through the application's answer"
    end

    def test_an_application_s_own_refusal_is_not_sesam_s
        app.helpers UNRELATED
        assert_equal 401, call(:get, "/secret")
        assert_equal "sign_in_required", reply["code"],
                     "sesam refused through the application's refusal"
    end

    def test_a_declared_replies_renders_answers
        app.set :test_replies, TEXT
        assert_equal 200, call(:get, "/session", peer: LAN)
        assert_match(%r{\Atext:/session:\{"name":"lan:}, last_response.body)
        assert_equal "text/plain", last_response.content_type
    end

    def test_what_it_leaves_out_is_sesam_s
        app.set :test_replies, TEXT
        assert_equal 401, call(:get, "/secret")
        assert_equal "sign_in_required", reply["code"]
    end

    def test_a_replies_rendering_what_sesam_renders_not_is_refused
        app.set :test_replies,
                Class.new(Sesam::Web::Replies) { def refuse(*) = nil }
        failed = assert_raises(Sesam::Web::BindError) { WebSupport.bind(app) }
        assert_match(/refuse/, failed.message, "the stray method is named")
    end

    # A renderer returning anything but its media type and body fails
    # the request, never answers what it returned.
    def test_a_renderer_returning_no_pair_fails
        app.set :test_replies,
                Class.new(Sesam::Web::Replies) { def answer(_, data) = data }
        failed = assert_raises(Sesam::Error) do
            call(:get, "/session", peer: LAN)
        end
        assert_match(/replies' answer returns \[media_type, body\]/,
                     failed.message)
    end
end
