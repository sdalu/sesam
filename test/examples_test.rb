# frozen_string_literal: true

require "json"
require "rack"
require "rack/test"
require "stringio"

require "test_helper"
require_relative "../examples/support"

# The examples under examples/, each booted from its config.ru as
# rackup would (Rack::Builder.parse_file) and walked along its main
# path, so that none drifts from what sesam does: an example broken is
# a test red. Each runs on the store the suite runs on (SESAM_STORE,
# which the examples read too) unless it names its own. What an
# example prints (its mails, a key minted at boot) is kept in @said,
# not on the suite's output.
module ExampleRun
    include Rack::Test::Methods

    ROOT = File.expand_path("../examples", __dir__)

    # Where the examples are reached in development: Sinatra's host
    # authorization lets localhost through there.
    HOST = "localhost"

    def setup
        @said = StringIO.new
        @output = $stdout
        $stdout = @said
    end

    # What the outbox still runs is printed into @said too.
    def teardown
        drain if app
        $stdout = @output
    end

    # The application examples/NAME/config.ru runs.
    def boot(name)
        @app = Rack::Builder.parse_file(File.join(ROOT, name, "config.ru"))
    end

    attr_reader :app

    # A call as a browser makes it over https; the status, once what it
    # delivered to the outbox ran.
    def call(verb, path, body = nil, host: HOST, **headers)
        send(verb, "https://#{host}#{path}", body && JSON.generate(body),
             { "CONTENT_TYPE" => "application/json" }.merge(headers))
        drain
        last_response.status
    end

    def drain = app.settings.sesam.outbox.drain

    def reply = JSON.parse(last_response.body)

    # The password an example gives alice at boot, its example-only
    # fallback (ALICE_PASSWORD unset).
    def password = SesamExample.secret("ALICE_PASSWORD")

    def signed_in_as_alice
        call(:post, "/session/password", { name: "alice", password: })
    end
end

# examples/minimal: alice, added at boot with a password, signs in,
# reaches the route behind sesam_user!, and signs out.
class MinimalExampleTest < Minitest::Test
    include ExampleRun

    def setup
        super
        boot("minimal")
    end

    def test_alice_signs_in_and_reaches_the_route
        assert_equal 200, signed_in_as_alice, "alice's sign-in refused"
        assert_equal 200, call(:get, "/secret")
        assert_equal "alice", reply.dig("data", "user"),
                     "the route does not answer alice"
    end

    def test_the_route_refuses_a_caller_with_no_session
        assert_equal 401, call(:get, "/secret"),
                     "the route answered a caller with no session"
    end

    def test_signing_out_ends_the_session
        signed_in_as_alice
        call(:delete, "/session")
        assert_equal 401, call(:get, "/secret"),
                     "the route answered after signing out"
    end

    # Its secrets unset, an example does not start in production: the
    # fallback is in this tree for anyone to read.
    def test_production_refuses_the_fallback_secrets
        held = ENV.fetch("RACK_ENV", nil)
        ENV["RACK_ENV"] = "production"
        error = assert_raises(RuntimeError) { boot("minimal") }
        assert_match(/ALICE_PASSWORD is not set/, error.message,
                     "a fallback secret served in production")
    ensure
        ENV["RACK_ENV"] = held
    end
end
