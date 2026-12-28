# frozen_string_literal: true

require "web_support"

# A refusal as a page meets it: the English, the field, and the code and
# values it translates by; and an application's own `refusal` handed
# sesam's Refused, carrying its Message, never a sentence to match,
# answered at the refusal's status, whatever it renders.
class RefusalTest < Minitest::Test
    include WebSupport

    def test_a_refusal_carries_its_code_and_values
        assert_equal 401, call(:get, "/secret")
        assert_equal({ "error" => Sesam::MESSAGES[:sign_in_required],
                       "field" => nil, "code" => "sign_in_required",
                       "values" => {} }, reply)
    end

    # A password refused by the rules says which rule, with its value,
    # and that the password is what was refused.
    def test_a_new_password_refused_says_the_rule
        token = users.invite("alice")
        assert_equal 422, call(:post, "/session/invite",
                               { token:, password: "short" })
        assert_equal "password_too_short", reply["code"]
        assert_equal({ "shortest" => 12 }, reply["values"])
        assert_equal "password", reply["field"]
    end

    # Too many tries: how long, at most, in the body and in Retry-After,
    # alike: the window less the moments the failures took (Throttle
    # computes it exactly; its own tests pin that).
    def test_too_many_tries_says_how_long
        five_wrong_passwords
        assert_equal 429, call(:post, "/session/password",
                               { name: "alice", password: PASSWORD })
        assert_equal "too_many_tries", reply["code"]
        seconds = reply.dig("values", "seconds")
        assert_includes 890..900, seconds
        assert_equal seconds.to_s, last_response.headers["Retry-After"]
    end

    def test_an_application_s_refusal_is_handed_the_message
        heard = []
        @app = listening(heard)
        WebSupport.bind(@app)
        assert_equal 401, get("https://#{HOST}/secret", nil, from(WAN)).status
        assert_equal "sign_in_required", last_response.body
        failed = heard.first
        assert_equal [401, :sign_in_required, nil],
                     [failed.status, failed.said.code, failed.field]
    end

    # A Refused says a Message, nothing else.
    def test_the_default_refuse_takes_a_message_only
        assert_raises(TypeError) do
            Sesam::Web::Refused.new(403, "a sentence")
        end
    end

    # A renderer whose refusal writes down what it is handed.
    def self.own_refusal(heard)
        Class.new(Sesam::Web::Replies) do
            define_method(:refusal) do |_ctx, failed|
                heard << failed
                ["text/plain", failed.code.to_s]
            end
        end
    end

    private

    def five_wrong_passwords
        users.password!("alice", PASSWORD)
        5.times do
            call(:post, "/session/password",
                 { name: "alice", password: "wrong password!!" })
        end
    end

    # An application whose declared refusal writes down what it is
    # handed.
    def listening(heard)
        TestApp.plain(settings, @told, @profiles) do
            set :test_replies, RefusalTest.own_refusal(heard)
            before { sesam.admit! }
            get("/secret") { "secret" }
        end
    end
end
