# frozen_string_literal: true

require "web_support"

# A request's body is read once: the object sesam_body gives is the
# one every later call returns, the application's first, sesam's after.
# A body said to be nothing is taken only empty: a page elsewhere can
# send a typeless one without a preflight.
class BodyOnceTest < Minitest::Test
    include WebSupport

    # The application reads the body before sesam's route does.
    def app
        @app ||= super.tap do |built|
            built.before("/session/password") { sesam_body }
            built.post("/twice") do
                sesam_answer({ same: sesam_body.equal?(sesam_body),
                               body: sesam_body })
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

    private

    # A POST whose request says no media type at all: rack-test sets
    # none for an input given whole.
    def typeless(text, path: "/session/password", peer: WAN)
        post("https://#{HOST}#{path}", nil, from(peer, input: text))
        last_response.status
    end
end
