# frozen_string_literal: true

require "test_helper"
require "sesam/web/sinatra_extension"

# No constant under Sesam::Web repeats one under Sesam: inside the web
# layer, a name means the core's or the web's, never both, so no code
# there writes Tokens and finds another Tokens than it meant.
class WebConstantsTest < Minitest::Test
    def test_no_web_constant_repeats_a_core_one
        assert_empty Sesam::Web.constants & Sesam.constants
    end

    def test_sinatra_inside_sesam_is_sinatra_s_own
        assert_equal ::Sinatra, Sesam::Web.const_get(:Sinatra)
        refute Sesam.const_defined?(:Sinatra, false)
    end
end
