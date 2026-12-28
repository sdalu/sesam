# frozen_string_literal: true

require "web_support"

# What a detached Request keeps of its request's env (Detached::KEPT)
# is a frozen copy of each text: a value the request's own env shares
# (a server reusing its buffers, a middleware rewriting a header after
# the answer) changed later is not what the hook run by the outbox
# reads; the error stream and the logger are those objects themselves.
class DetachedCopiesTest < Minitest::Test
    include WebSupport

    def setup
        super
        @env = Rack::MockRequest.env_for(
            "https://#{HOST}/session", "HTTP_USER_AGENT" => +"agent/1"
        )
    end

    def test_a_kept_text_is_a_frozen_copy
        detached = detached_env
        @env["HTTP_USER_AGENT"] << " changed"
        @env["PATH_INFO"].replace("/elsewhere")
        assert_equal ["agent/1", "/session"],
                     detached.values_at("HTTP_USER_AGENT", "PATH_INFO")
        texts = detached.values.grep(String)
        assert texts.all?(&:frozen?), "a kept text is not frozen"
    end

    def test_the_error_stream_is_the_request_s_own
        assert_same @env["rack.errors"], detached_env["rack.errors"]
    end

    private

    # The env of the Request Detached makes of a request on @env.
    def detached_env
        endpoint = Sesam::Web::SinatraExtension.endpoint(app)
        request = endpoint.request(Rack::Request.new(@env))
        Sesam::Web::Detached.of(request).env
    end
end
