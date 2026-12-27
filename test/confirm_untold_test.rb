# frozen_string_literal: true

require "web_support"

# sesam_confirm! with no block tells its `kind` to sesam_confirm_by
# alone, which a `by:` given leaves unasked: a kind given with both
# would be told to nobody, so it raises ArgumentError. A `by:` false
# asks sesam_confirm_by as none does, which is told the kind. With a
# block the kind marks the change, and both stay valid.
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
                sesam_confirm!(body, by: %w[password], kind: :noted, &block)
                sesam_answer({})
            end
            not_by(built, @told)
        end
    end

    def test_a_kind_with_by_and_no_block_is_refused
        refused = assert_raises(ArgumentError) { confirming({}) }
        assert_match(/by:/, refused.message, "refused for another reason")
    end

    def test_a_kind_with_by_false_is_told
        assert_equal 200, call(:post, "/own/confirm-not-by",
                               { current: PASSWORD })
        assert_includes @told, %i[confirm_by noted],
                        "sesam_confirm_by not told the kind"
    end

    def test_a_kind_with_by_and_a_block_is_taken
        assert_equal 200, confirming({ block: true })
    end

    private

    # POST /own/confirm-not-by: a confirmation with `by: false`, a
    # kind and no block, sesam_confirm_by writing down its kind.
    def not_by(built, told)
        built.define_method(:sesam_confirm_by) do |name, usable, kind|
            told << [:confirm_by, kind]
            super(name, usable, kind)
        end
        built.post("/own/confirm-not-by") do
            sesam_confirm!(sesam_body, by: false, kind: :noted)
            sesam_answer({})
        end
    end

    def confirming(extra)
        call(:post, "/own/confirm-by", { current: PASSWORD }.merge(extra))
    end
end
