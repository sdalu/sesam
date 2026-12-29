# frozen_string_literal: true

require "web_support"

# What the application adds to GET /session and to an invitation's
# check (the profile hook) never names a key of sesam's: one list,
# refused on both routes alike, whichever of its keys each answers.
# And the hooks are asked of a user, never of nobody: no profile for a
# LAN address no user has, no confirm_by where nothing can confirm.
class ProfileKeysTest < Minitest::Test
    include WebSupport

    OWN = %w[name via how by password confirm origin sign_in expires_at
             second].freeze

    def test_the_keys_each_route_answers_are_the_list
        answered = keys_of(:session) | keys_of(:check)
        assert_equal OWN.sort, answered.sort
        assert_equal OWN.sort, Sesam::Web::SessionRoutes::OWN.map(&:to_s).sort
        assert_predicate Sesam::Web::SessionRoutes::OWN, :frozen?
    end

    OWN.each do |key|
        define_method(:"test_a_profile_naming_#{key}_is_refused_on_both") do
            @profiles["alice"] = { key => "the application's" }
            %i[session check].each do |route|
                error = assert_raises(Sesam::Error, route.to_s) { keys_of(route) }
                assert_match(/\Aprofile: #{key} is sesam's own/, error.message)
            end
        end
    end

    def test_no_profile_is_asked_for_a_lan_address_no_user_has
        asked = asked_of(:profile, {})
        call(:get, "/session", peer: LAN)
        assert_empty asked
        users.address!("alice", LAN)
        call(:get, "/session", peer: LAN)
        assert_equal ["alice"], asked.map(&:first)
    end

    def test_no_confirmation_is_asked_where_nothing_can_confirm
        asked = asked_of(:confirm_by, [])
        call(:get, "/session", peer: LAN)
        assert_equal [], reply.dig("data", "confirm")
        call(:get, "/session", **cookie_env("alice"))
        assert_equal [["alice", ["fresh"], nil]], asked
    end

    # A `by:` naming no kind of sesam's is a mistake of the route's,
    # whoever calls it.
    def test_a_by_is_checked_where_nothing_can_confirm
        app.post("/stray") { sesam.confirm!({}, by: %w[whim]) }
        keyed("carol", carol = "carol-#{"0" * 32}")
        error = assert_raises(Sesam::Error) do
            call(:post, "/stray", {}, "HTTP_AUTHORIZATION" => "Bearer #{carol}")
        end
        assert_match(/confirm!'s by: whim/, error.message)
    end

    private

    # The keys `route` answers of alice.
    def keys_of(route)
        if route == :session
            call(:get, "/session", **cookie_env("alice"))
        else
            call(:post, "/session/invite/check",
                 { token: users.invite("alice") })
        end
        reply["data"].keys
    end

    # What hook `name` is asked from here, answering `answer`.
    def asked_of(name, answer)
        asked = []
        hooks.define_method(name) do |_ctx, *given|
            asked << given
            answer
        end
        asked
    end
end
