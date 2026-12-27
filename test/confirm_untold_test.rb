# frozen_string_literal: true

require "web_support"

# sesam_confirm! with no block tells its `purpose` to sesam_confirm_by
# alone, which a `by:` given leaves unasked: a purpose given with both
# would be told to nobody, so it raises ArgumentError. A `by:` false
# asks sesam_confirm_by as none does, which is told the purpose. With a
# block the purpose marks the change, and both stay valid.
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
            not_by(built, @told)
        end
    end

    def test_a_purpose_with_by_and_no_block_is_refused
        refused = assert_raises(ArgumentError) { confirming({}) }
        assert_match(/by:/, refused.message, "refused for another reason")
    end

    def test_a_purpose_with_by_false_is_told
        assert_equal 200, call(:post, "/own/confirm-not-by",
                               { current: PASSWORD })
        assert_includes @told, %i[confirm_by noted],
                        "sesam_confirm_by not told the purpose"
    end

    def test_a_purpose_with_by_and_a_block_is_taken
        assert_equal 200, confirming({ block: true })
    end

    private

    # POST /own/confirm-not-by: a confirmation with `by: false`, a
    # purpose and no block, sesam_confirm_by writing down its purpose.
    def not_by(built, told)
        built.define_method(:sesam_confirm_by) do |name, usable, purpose|
            told << [:confirm_by, purpose]
            super(name, usable, purpose)
        end
        built.post("/own/confirm-not-by") do
            sesam_confirm!(sesam_body, by: false, purpose: :noted)
            sesam_answer({})
        end
    end

    def confirming(extra)
        call(:post, "/own/confirm-by", { current: PASSWORD }.merge(extra))
    end
end
