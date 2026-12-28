# frozen_string_literal: true

require "test_helper"
require "sesam/web"

# sesam's routes as one matcher (Web::TABLE), which every front asks:
# each route of every set matched by its verb and exact path, a HEAD
# as its GET, a capture one segment of the path; any other verb or
# path, a trailing slash added among them, none of sesam's.
class RouteTableTest < Minitest::Test
    TABLE = Sesam::Web::TABLE

    def test_every_route_is_matched_as_its_set_s
        routes.each do |set, route|
            found = matched(route)
            refute_nil found, "#{route.verb} #{route.path} not matched"
            assert_equal [set, route, route.action, route.open],
                         [found.set, found.route, found.action, found.open]
        end
    end

    def test_an_unknown_path_or_verb_is_none
        assert_nil TABLE.match("GET", "/secret")
        assert_nil TABLE.match("PATCH", "/session")
        assert_nil TABLE.match("OPTIONS", "/session")
        assert_nil TABLE.match("GET", "/passkeys/one/two")
        assert_nil TABLE.match("DELETE", "/passkeys/")
    end

    def test_a_head_is_its_get
        found = TABLE.match("HEAD", "/session")
        assert_equal :whoami, found&.action
        assert_nil TABLE.match("HEAD", "/session/password"),
                   "a HEAD matched a route that has no GET"
    end

    def test_a_trailing_slash_is_another_path
        assert_nil TABLE.match("GET", "/session/")
        assert_nil TABLE.match("POST", "/session/password/")
        assert_nil TABLE.match("GET", "/passkeys/")
    end

    def test_a_capture_is_one_segment_of_the_path
        found = TABLE.match("DELETE", "/passkeys/abc-_d")
        assert_equal :passkey_remove, found.action
        assert_equal({ "id" => "abc-_d" }, found.params)
        assert_equal({ "id" => "a b" },
                     TABLE.match("DELETE", "/passkeys/a%20b").params)
        assert_equal({}, TABLE.match("GET", "/session").params)
    end

    # The path is the request's own, its query apart: `?id=` names no
    # passkey.
    def test_a_capture_reads_no_query_string
        env = Rack::MockRequest.env_for("/passkeys/abc?id=other",
                                        method: "DELETE")
        request = Rack::Request.new(env)
        found = TABLE.match(request.request_method, request.path_info)
        assert_equal({ "id" => "abc" }, found.params)
    end

    def test_the_openness_is_the_table_s
        assert Sesam::Web.open?("POST", "/session/password")
        refute Sesam::Web.open?("GET", "/session")
        refute Sesam::Web.open?("POST", "/session/password/")
        refute Sesam::Web.open?("GET", "/secret")
    end

    private

    def routes
        Sesam::Web::SETS.flat_map { |set| set::ROUTES.map { [set, it] } }
    end

    # `route` matched by its verb and its path, each capture given a
    # value.
    def matched(route)
        TABLE.match(route.verb.to_s.upcase, route.path.gsub(/:\w+/, "x"))
    end
end
