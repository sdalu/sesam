# frozen_string_literal: true

require "web_support"

# A request's Web::Request belongs to the application class whose
# front made it, and a request is dispatched once, through one front:
# two applications seeing one env (Rack::Cascade) never share an
# admission, the second being an AnswerError before its gate runs.
class RequestPerAppTest < Minitest::Test
    include WebSupport

    # The first trusts the LAN and has no /secret (404, so the cascade
    # goes on); the second trusts no LAN and answers /secret.
    def app
        @app ||= Rack::Cascade.new([gated(settings), gated(settings(lan: []),
                                                           secret: true)])
    end

    def test_the_second_application_is_an_answer_error
        error = assert_raises(Sesam::Web::AnswerError) do
            call(:get, "/secret", peer: LAN)
        end
        assert_match(/was dispatched again/, error.message)
    end

    def test_each_application_still_admits_by_its_own_settings
        @app = gated(settings, secret: true)
        assert_equal 200, call(:get, "/secret", peer: LAN)
        assert_equal "lan:#{LAN}", reply.dig("data", "who")
    end

    private

    def gated(given, secret: false)
        built = TestApp.plain(given, @told, @profiles) do
            get("/secret") { sesam.answer({ who: sesam.who }) } if secret
        end
        WebSupport.bind(built)
    end

    # The status once the outbox drained; a cascade has no settings.
    def call(verb, path, body = nil, peer: WAN, **headers)
        send(verb, "https://#{HOST}#{path}", body && JSON.generate(body),
             from(peer, "CONTENT_TYPE" => "application/json", **headers))
        last_response.status
    end
end
