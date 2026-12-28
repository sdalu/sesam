# frozen_string_literal: true

require "front_rules"
require "sesam/web/sinatra_extension"

# The NotFound Sinatra raises itself for a request no route answers (a
# pass to no later route, a path no route matches) is its normal end,
# as Roda's unmatched 404 is: what the request wrote reaches the 404.
# A NotFound the application raises is an exception like any other,
# which takes back what was written before it.
class SinatraNotFoundTest < Minitest::Test
    include FrontCalls

    def test_a_pass_to_no_route_keeps_the_route_s_sign_in
        got = call("GET", "/passed", peer: LAN)
        assert_equal [404, SESSION], [got.status, signed(got)]
    end

    def test_a_path_no_route_matches_keeps_a_filter_s_sign_in
        got = call("GET", "/filtered/nowhere", peer: LAN)
        assert_equal [404, SESSION], [got.status, signed(got)]
    end

    def test_a_not_found_the_route_raises_takes_back_its_sign_in
        got = call("GET", "/raised", peer: LAN)
        assert_equal [404, nil], [got.status, signed(got)]
    end

    # So is one an application's own route_missing raises: the
    # application's, not Sinatra's.
    def test_a_not_found_the_application_s_route_missing_raises_takes_back
        @app = Sesam::Web::SinatraExtension.bind(SinatraNotFoundTest.missing,
                                                 settings:)
        got = call("GET", "/filtered/nowhere", peer: LAN)
        assert_equal [404, nil], [got.status, signed(got)]
    end

    # The application, its own route_missing raising NotFound.
    def self.missing
        Class.new(Sinatra::Base) do
            register Sesam::Web::SinatraExtension
            set :host_authorization, { permitted_hosts: [] }
            set :show_exceptions, false
            SinatraNotFoundTest.routes(self)
            define_method(:route_missing) { raise Sinatra::NotFound }
        end
    end

    def self.application
        Class.new(Sinatra::Base) do
            register Sesam::Web::SinatraExtension
            set :host_authorization, { permitted_hosts: [] }
            set :show_exceptions, false
            SinatraNotFoundTest.routes(self)
        end
    end

    def self.routes(app)
        app.before("/filtered/*") { FrontRules.signed!(sesam) }
        app.get("/passed") do
            FrontRules.signed!(sesam)
            pass
        end
        app.get("/raised") do
            FrontRules.signed!(sesam)
            raise Sinatra::NotFound
        end
    end

    private

    def signed(got)
        value = got.headers["set-cookie"]
        value && masked(value)
    end

    def built(given, _)
        Sesam::Web::SinatraExtension.bind(SinatraNotFoundTest.application,
                                          settings: given)
    end
end
