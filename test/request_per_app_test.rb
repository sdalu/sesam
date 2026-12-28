# frozen_string_literal: true

require "web_support"

# A request's Web::Request belongs to the application instance that
# made it: two applications seeing one env (Rack::Cascade) each run
# their own gate, with their own Settings, the first's admission
# never the second's.
class RequestPerAppTest < Minitest::Test
    include WebSupport

    # The first trusts the LAN and has no /secret (404, so the cascade
    # goes on); the second trusts no LAN and answers /secret.
    def app
        @app ||= Rack::Cascade.new([gated(settings), gated(settings(lan: []),
                                                           secret: true)])
    end

    def test_the_second_application_runs_its_own_gate
        assert_refusal 401, "sign_in_required",
                       call(:get, "/secret", peer: LAN),
                       "the second application took the first's admission"
    end

    def test_each_application_still_admits_by_its_own_settings
        @app = gated(settings, secret: true)
        assert_equal 200, call(:get, "/secret", peer: LAN)
        assert_equal "lan:#{LAN}", reply.dig("data", "who")
    end

    private

    def gated(sesam, secret: false)
        built = Class.new(Sinatra::Base) do
            register Sesam::Web
            set :sesam, sesam
            WebSupport::TestApp.settings(self)
            WebSupport::TestApp.gate(self)
            get("/secret") { sesam_answer({ who: sesam_who }) } if secret
        end
        Sesam::Web.bind(built)
    end

    # The status once the outbox drained; a cascade has no settings.
    def call(verb, path, body = nil, peer: WAN, **headers)
        send(verb, "https://#{HOST}#{path}", body && JSON.generate(body),
             from(peer, "CONTENT_TYPE" => "application/json", **headers))
        last_response.status
    end
end
