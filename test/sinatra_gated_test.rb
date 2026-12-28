# frozen_string_literal: true

require "tmpdir"

require "web_support"

# A Sinatra application bound behind sesam is gated whole, as the Rack
# and Roda fronts gate theirs: every request that is not one of
# sesam's routes is admitted (same_origin!, then admit!) by the
# middleware registering mounts (SinatraExtension::Mounted), before
# any filter, route or static file of the application's, which writes
# no gate of its own.
class SinatraGatedTest < Minitest::Test
    include WebSupport

    def setup
        super
        @ran = []
        @public = Dir.mktmpdir("sesam-public")
        File.write(File.join(@public, "page.txt"), "a page")
    end

    def teardown = FileUtils.remove_entry(@public)

    # An application with no gate of its own: a filter, a route for a
    # user, a write and a public folder, @ran noting what of it ran.
    def app
        ran = @ran
        folder = @public
        @app ||= TestApp.plain(settings, @told, @profiles) do
            set :static, true
            set :public_folder, folder
            before { ran << :before }
            get("/mine") { sesam.answer({ user: sesam.user! }) }
            post("/write") { sesam.answer(ran << :write) }
        end
    end

    def test_a_route_is_refused_to_a_caller_not_signed_in
        assert_refusal 401, "sign_in_required", call(:get, "/mine")
        assert_equal "no-store", last_response.headers["Cache-Control"]
        assert_empty @ran, "the application ran for a caller refused"
    end

    def test_a_route_is_served_to_a_caller_signed_in
        assert_equal 200, signed_in_as_alice
        assert_equal 200, call(:get, "/mine")
        assert_equal "alice", reply.dig("data", "user")
    end

    def test_a_cross_site_write_is_refused_before_the_route
        cross = { "HTTP_SEC_FETCH_SITE" => "cross-site" }
        assert_refusal 403, "cross_origin",
                       call(:post, "/write", {}, peer: LAN, **cross)
        assert_empty @ran, "the application ran for a cross-site write"
    end

    def test_a_public_file_is_not_served_unadmitted
        assert_refusal 401, "sign_in_required", call(:get, "/page.txt")
        assert_equal 200, call(:get, "/page.txt", peer: LAN)
        assert_equal "a page", last_response.body
    end
end
