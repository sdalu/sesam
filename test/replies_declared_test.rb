# frozen_string_literal: true

require "web_support"

# How sesam renders is declared, never guessed from a name: the
# application's own `answer` or `refusal` is its own, and sesam's
# routes keep sesam's JSON; a module given as `sesam_replies` renders
# instead, what it leaves out rendered by sesam's own.
class RepliesDeclaredTest < Minitest::Test
    include WebSupport

    # An application's own helpers, of the same names, for its own use.
    UNRELATED = Module.new do
        def answer(_question) = "forty-two"
        def refusal(_failed) = "no"
    end

    # A declared renderer: answers as text, refusals left to sesam.
    TEXT = Module.new do
        def answer(data)
            content_type :text
            "text:#{data.to_json}"
        end
    end

    def test_an_application_s_own_answer_is_not_sesam_s
        @app = built { helpers UNRELATED }
        assert_equal 200, call(:get, "/session", peer: LAN)
        assert_equal "lan:#{LAN}", reply.dig("data", "name"),
                     "sesam answered through the application's answer"
    end

    def test_an_application_s_own_refusal_is_not_sesam_s
        @app = built { helpers UNRELATED }
        assert_equal 401, call(:get, "/secret")
        assert_equal "sign_in_required", reply["code"],
                     "sesam refused through the application's refusal"
    end

    def test_a_declared_module_renders_answers
        @app = built { set :sesam_replies, TEXT }
        assert_equal 200, call(:get, "/session", peer: LAN)
        assert_match(/\Atext:\{"name":"lan:/, last_response.body)
        assert_match(%r{\Atext/plain}, last_response.content_type)
    end

    def test_what_it_leaves_out_is_sesam_s
        @app = built { set :sesam_replies, TEXT }
        assert_equal 401, call(:get, "/secret")
        assert_equal "sign_in_required", reply["code"]
    end

    def test_a_module_rendering_what_sesam_renders_not_is_refused
        @app = built { set(:sesam_replies, Module.new { def refuse(*) = nil }) }
        failed = assert_raises(Sesam::Error) do
            call(:get, "/session", peer: LAN)
        end
        assert_match(/refuse/, failed.message, "the stray method is named")
    end

    private

    def built(&)
        sesam = settings
        Class.new(Sinatra::Base) do
            register Sesam::Web
            set :sesam, sesam
            WebSupport::TestApp.settings(self)
            WebSupport::TestApp.gate(self)
            WebSupport::TestApp.routes(self)
            class_eval(&)
        end
    end
end
