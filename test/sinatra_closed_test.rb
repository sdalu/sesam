# frozen_string_literal: true

require "front_rules"
require "sesam/web/sinatra_extension"

# A body a refusal replaces on Sinatra is closed, as Rack asks of
# whoever drops one, and once: an error block's body an after filter's
# refusal replaces, and a route's 404 body its not-found block's
# refusal replaces, each noted in `reached` as it closes.
class SinatraClosedTest < Minitest::Test
    include FrontCalls

    def test_an_error_block_s_body_a_filter_refusal_replaced_closes_once
        assert_refused_alone call("GET", "/handled/closing", peer: LAN)
        assert_equal [:closed], @reached
    end

    def test_a_body_a_not_found_block_s_refusal_replaced_is_closed
        assert_refused_alone call("GET", "/missing/closing", peer: LAN)
        assert_equal [:closed], @reached
    end

    # The application, each close noted in `reached`.
    def self.application(reached)
        Class.new(Sinatra::Base) do
            register Sesam::Web::SinatraExtension
            set :host_authorization, { permitted_hosts: [] }
            set :show_exceptions, false
            set :raise_errors, false
            SinatraClosedTest.routes(self, reached)
        end
    end

    # A body noting each close in `reached`: unlike Rack::BodyProxy's,
    # a second close is noted again.
    Closing = Struct.new(:reached) do
        def each = yield("closing")
        def close = reached << :closed
    end

    def self.routes(app, reached)
        closing = -> { Closing.new(reached) }
        app.get("/handled/closing") { raise IOError }
        app.error(IOError) { closing.call }
        app.after("/handled/closing") { sesam.user! }
        app.get("/missing/closing") { [404, {}, closing.call] }
        app.not_found { sesam.user! }
    end

    private

    # `got` sesam's refusal 403 user_required, no header but its media
    # type and no-store.
    def assert_refused_alone(got)
        assert_equal [403, "user_required"], said(got)
        assert_equal({ **JSON_TYPE, **NO_STORE }, shown(got))
    end

    def built(given, reached)
        Sesam::Web::SinatraExtension.bind(
            SinatraClosedTest.application(reached), settings: given
        )
    end
end
