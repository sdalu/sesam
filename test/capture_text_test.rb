# frozen_string_literal: true

require "web_support"

# A capture of sesam's routes is text, as a body's strings are: one
# that unescapes to invalid UTF-8 or holds NUL (/passkeys/%ff,
# /passkeys/%00) matches none of sesam's routes, so that it never
# reaches the store, whose driver would raise on it; the request is
# the application's, which knows no such path (404).
class CaptureTextTest < Minitest::Test
    include WebSupport

    NOT_TEXT = %w[%00 %ff a%00b %c3].freeze

    def test_a_capture_not_text_is_no_match
        NOT_TEXT.each do |id|
            assert_nil Sesam::Web::TABLE.match("DELETE", "/passkeys/#{id}"),
                       "#{id} matched"
        end
        assert_equal({ "id" => "café" },
                     Sesam::Web::TABLE.match("DELETE", "/passkeys/caf%C3%A9")
                                      .params)
    end

    def test_a_removal_named_by_no_text_is_not_found
        signed_in_as_alice
        NOT_TEXT.each do |id|
            assert_equal 404, call(:delete, "/passkeys/#{id}",
                                   { current: PASSWORD }), id
        end
    end
end
