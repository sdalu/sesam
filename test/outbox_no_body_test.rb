# frozen_string_literal: true

require "web_support"

# A hook run by the outbox reads the request's headers and env, never
# its body: the event carries a copy of the request without it, so no
# password survives the answer in a queued closure. The route's own
# request is left as it was.
class OutboxNoBodyTest < Minitest::Test
    include WebSupport

    NEW = "a new long enough password"

    # sesam_notify writing down what it finds of the request.
    def app
        @app ||= super.tap do |built|
            seen = @seen = []
            built.define_method(:sesam_notify) do |_name, kind|
                seen << { kind:, body: sesam_body, input: request.body.read,
                          env: request.env.inspect,
                          host: request.env["HTTP_HOST"] }
            end
        end
    end

    def test_a_queued_hook_finds_no_body
        signed_in_as_alice
        assert_equal 200, call(:put, "/session/password",
                               { current: PASSWORD, password: NEW })
        seen = @seen.find { it[:kind] == :password_set } or flunk "not told"
        assert_equal({}, seen[:body], "the hook read the body")
        assert_equal "", seen[:input], "the hook read the input"
        refute_includes seen[:env], NEW, "the new password is in its env"
        refute_includes seen[:env], PASSWORD, "the password is in its env"
        assert_equal HOST, seen[:host], "the hook lost the request's env"
    end
end
