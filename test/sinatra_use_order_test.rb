# frozen_string_literal: true

require "web_support"

# sesam's middleware (SinatraExtension::Mounted) is the first of the
# class's, wherever the class `use`s another: one used before
# `register`, or inherited from a parent class, sits behind the gate,
# as one used after it does.
class SinatraUseOrderTest < Minitest::Test
    include WebSupport

    # A middleware answering GET /inner itself, as one serving a page
    # of its own would.
    class Inner
        def initialize(app)
            @app = app
        end

        def call(env)
            return @app.call(env) unless env["PATH_INFO"] == "/inner"
            [200, { "content-type" => "text/plain" }, ["inner"]]
        end
    end

    attr_reader :app

    def test_a_use_before_register_is_gated
        served(Class.new(Sinatra::Base) do
            use Inner
            register Sesam::Web::SinatraExtension
        end)
        assert_gated
    end

    def test_a_parent_s_use_is_gated
        parent = Class.new(Sinatra::Base) { use Inner }
        served(Class.new(parent) { register Sesam::Web::SinatraExtension })
        assert_gated
    end

    private

    def served(klass)
        WebSupport::TestApp.settings(klass)
        @app = Sesam::Web::SinatraExtension.bind(klass, settings:)
    end

    # GET /inner refused off the LAN, served on it.
    def assert_gated
        get "https://#{HOST}/inner", nil, from(WAN)
        assert_equal 401, last_response.status, "served off the LAN"
        assert_refusal 401, "sign_in_required"
        get "https://#{HOST}/inner", nil, from(LAN)
        assert_equal [200, "inner"], [last_response.status, last_response.body]
    end
end
