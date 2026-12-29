# frozen_string_literal: true

require "web_support"

# sesam.body reads rack.input from its start and leaves it there, so
# that an application reading the body before sesam, or after it, sees
# it whole (Sinatra, whose request.body is rack.input).
class BodyRewoundTest < Minitest::Test
    include WebSupport

    def app
        @app ||= super.tap do |built|
            app_first(built)
            sesam_first(built)
        end
    end

    def app_first(built)
        built.post("/app-first") do
            mine = JSON.parse(request.body.read)
            sesam.answer({ mine:, sesams: sesam.body })
        end
    end

    def sesam_first(built)
        built.post("/sesam-first") do
            sesams = sesam.body
            sesam.answer({ sesams:, mine: JSON.parse(request.body.read) })
        end
    end

    def test_sesam_reads_a_body_the_application_read_first
        assert_equal 200, call(:post, "/app-first", { a: 1 }, peer: LAN),
                     reply["code"]
        assert_equal({ "mine" => { "a" => 1 }, "sesams" => { "a" => 1 } },
                     reply["data"])
    end

    def test_the_application_reads_a_body_sesam_read_first
        assert_equal 200, call(:post, "/sesam-first", { a: 1 }, peer: LAN),
                     reply["code"]
        assert_equal({ "sesams" => { "a" => 1 }, "mine" => { "a" => 1 } },
                     reply["data"])
    end
end
