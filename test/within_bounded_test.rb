# frozen_string_literal: true

require "web_support"

# A route's own freshness (`within:`) is bounded as fresh_for is: a
# whole number of seconds above 0 up to the session's lifetime, past
# which it would do nothing; anything else is a programming error
# (ArgumentError), at sesam.fresh! and sesam.confirm! alike.
class WithinBoundedTest < Minitest::Test
    include WebSupport

    def app
        @app ||= super.tap do |built|
            built.post("/fresh/:within") do
                within = JSON.parse(params["within"])
                sesam.answer({ name: sesam.fresh!(within:) })
            end
            confirming(built)
        end
    end

    # POST /confirmed/WITHIN: the caller confirmed within WITHIN.
    def confirming(built)
        built.post("/confirmed/:within") do
            within = JSON.parse(params["within"])
            api = sesam
            api.answer({ name: api.confirm!(api.body, within:) })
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

    # None, or less, would leave no session fresh; a fraction is no
    # setting's (fresh_for is whole seconds).
    def test_a_within_of_no_whole_seconds_above_0_raises
        %w[/fresh /confirmed].product(%w[0 -60 1.5]).each do |path, within|
            error = assert_raises(ArgumentError, "#{path}/#{within}") do
                call(:post, "#{path}/#{within}", {}, **held_bruno)
            end
            assert_match(/within: seconds, a whole number more than 0/,
                         error.message)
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
        { "HTTP_COOKIE" => "__Host-sesam_session=#{value}" }
    end
end
