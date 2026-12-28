# frozen_string_literal: true

require "test_helper"
require "sesam/web"

# A cookie an Output writes over a Set-Cookie list of another's (an
# application's answer, a list it reuses or froze) goes into a copy of
# it, so that the list is left as it was.
class OutputCookieListTest < Minitest::Test
    def test_a_cookie_leaves_a_given_set_cookie_list_as_it_was
        given = %w[a=1]
        [given, given.dup.freeze].each do |list|
            headers = { "set-cookie" => list }
            output = Sesam::Web::Output.new
            output.cookie("b", { value: "2" })
            output.applied!(headers)
            assert_equal [%w[a=1], %w[a=1 b=2]],
                         [list, headers["set-cookie"]]
        end
    end
end
