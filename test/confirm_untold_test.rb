# frozen_string_literal: true

require "web_support"

# sesam_confirm! with no block tells its `purpose` to sesam_confirm_by
# alone, which a `by:` given leaves unasked: a purpose given with both
# would be told to nobody, so it raises ArgumentError. With a block the
# purpose marks the change, and both stay valid.
class ConfirmUntoldTest < Minitest::Test
    include WebSupport

    def setup
        super
        signed_in_as_alice
    end

    def app
        @app ||= super.tap do |built|
            built.post("/own/confirm-by") do
                body = sesam_body
                block = proc {} if body["block"]
                sesam_confirm!(body, by: %w[password], purpose: :noted, &block)
                sesam_answer({})
            end
        end
    end

    def test_a_purpose_with_by_and_no_block_is_refused
        refused = assert_raises(ArgumentError) { confirming({}) }
        assert_match(/by:/, refused.message, "refused for another reason")
    end

    def test_a_purpose_with_by_and_a_block_is_taken
        assert_equal 200, confirming({ block: true })
    end

    private

    def confirming(extra)
        call(:post, "/own/confirm-by", { current: PASSWORD }.merge(extra))
    end
end
