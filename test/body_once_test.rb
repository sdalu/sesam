# frozen_string_literal: true

require "web_support"

# A request's body is read once: the object sesam.body gives is the
# one every later call returns, and another application seeing the
# env (a middleware in front of sesam's) reads it first, sesam after.
# A body refused is kept refused, so that every Request on the env
# answers alike. A body said to be nothing is taken only empty: a page
# elsewhere can send a typeless one without a preflight.
class BodyOnceTest < Minitest::Test
    include WebSupport

    # Another application reads the body of POST /session/password
    # before sesam's route does, on the same env: a filter of the
    # application's own never runs before one of sesam's routes.
    def build_rack_test_session(_name)
        inner = app
        Rack::Test::Session.new(lambda do |env|
            BodyOnceTest.read_first(inner, env)
            inner.call(env)
        end)
    end

    # Its refusal of a body is its own to answer: here none.
    def self.read_first(app, env)
        return unless env["PATH_INFO"] == "/session/password"
        endpoint = Sesam::Web::SinatraExtension.endpoint(app)
        endpoint.request(Rack::Request.new(env)).body
    rescue Sesam::Web::Refused
        nil
    end

    def app
        @app ||= super.tap do |built|
            built.post("/twice") do
                sesam.answer({ same: sesam.body.equal?(sesam.body),
                               body: sesam.body })
            end
        end
    end

    def test_a_body_read_by_the_application_is_still_sesam_s
        users.password!("alice", PASSWORD)
        call(:post, "/session/password",
             { name: "alice", password: PASSWORD })
        assert_equal 200, last_response.status,
                     "sesam's route saw the body empty: #{reply["code"]}"
    end

    def test_every_call_returns_the_same_object
        assert_equal 200, call(:post, "/twice", { a: 1 }, peer: LAN)
        assert_equal({ "same" => true, "body" => { "a" => 1 } },
                     reply["data"], "a second call parsed again")
    end

    def test_a_typeless_body_with_text_is_refused
        users.password!("alice", PASSWORD)
        assert_equal 415, typeless(JSON.generate({ name: "alice",
                                                   password: PASSWORD })),
                     "a typeless body was taken: #{reply["code"]}"
        assert_equal "body_not_said_json", reply["code"]
        assert_nil last_response.headers["Set-Cookie"]
    end

    def test_a_typeless_empty_body_is_none
        assert_equal 200, typeless("", path: "/twice", peer: LAN)
        assert_equal({}, reply.dig("data", "body"))
    end

    # A body refused is refused alike to every Request on its env: the
    # refusal is kept as the body would be, never a {} for the second.
    def test_a_refused_body_is_refused_to_every_request_on_its_env
        env = Rack::MockRequest.env_for(
            "https://#{HOST}/session/password",
            method: "POST", input: "{", "CONTENT_TYPE" => "application/json"
        )
        said = Array.new(2) do
            refused = assert_raises(Sesam::Web::Refused) { body_of(env) }
            [refused.status, refused.said.code]
        end
        assert_equal [[422, :body_not_json]] * 2, said
    end

    private

    # The body a Request of the application's Endpoint reads of `env`.
    def body_of(env)
        endpoint = Sesam::Web::SinatraExtension.endpoint(app)
        endpoint.request(Rack::Request.new(env)).body
    end

    # A POST whose request says no media type at all: rack-test sets
    # none for an input given whole.
    def typeless(text, path: "/session/password", peer: WAN)
        post("https://#{HOST}#{path}", nil, from(peer, input: text))
        last_response.status
    end
end
