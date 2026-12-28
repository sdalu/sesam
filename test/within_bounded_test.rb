# frozen_string_literal: true

require "web_support"

# A route's own freshness (`within:`) is bounded as fresh_for is: past
# the session's lifetime it would do nothing, and is a programming
# error (ArgumentError), at sesam_fresh! and sesam_confirm! alike; up
# to the lifetime it is taken.
class WithinBoundedTest < Minitest::Test
    include WebSupport

    def app
        @app ||= super.tap do |built|
            built.post("/fresh/:within") do
                within = Integer(params["within"])
                sesam_answer({ name: sesam_fresh!(within:) })
            end
            built.post("/confirmed/:within") do
                within = Integer(params["within"])
                sesam_answer({ name: sesam_confirm!(sesam_body, within:) })
            end
        end
    end

    def test_a_within_past_the_lifetime_raises
        %w[/fresh /confirmed].each do |path|
            error = assert_raises(ArgumentError) do
                call(:post, "#{path}/3601", {}, **held_bruno)
            end
            assert_match(/within: .*lifetime \(3600\)/, error.message)
        end
    end

    def test_a_within_of_the_lifetime_is_taken
        %w[/fresh /confirmed].each do |path|
            assert_equal 200, call(:post, "#{path}/3600", {}, **held_bruno)
        end
    end

    private

    # A browser holding bruno's session (no password, no passkey: a
    # recent sign-in confirms him), given a minute ago.
    def held_bruno
        clear_cookies
        value = session.cookie_for("bruno", "/", how: "passkey",
                                                 gens: gens_of("bruno"),
                                                 now: Time.now - 60)[:value]
        { "HTTP_COOKIE" => "sesam_session=#{value}" }
    end
end
