# frozen_string_literal: true

require "web_support"

# Two changes of the caller's own in one request (sesam_confirm!'s
# block, twice): the first renews their ways generation, and the
# request then holds the renewed one, so that the second is guarded
# against what the first left rather than refused as a conflict with
# it. Both are kept.
class ConfirmTwiceTest < Minitest::Test
    include WebSupport

    def setup
        super
        signed_in_as_alice
    end

    def test_two_changes_in_one_request_are_both_kept
        assert_equal 200, call(:post, "/own/twice", { current: PASSWORD }),
                     "the second change of one request refused"
        assert_equal %w[first second], @told.grep(String),
                     "both changes not kept"
    end

    def app
        @app ||= super.tap { twice_route(it, @told) }
    end

    private

    # POST /own/twice: two changes confirmed by the one body, each
    # written down once kept.
    def twice_route(built, told)
        built.post("/own/twice") do
            body = sesam_body
            %w[first second].each do |which|
                sesam_confirm!(body) do |_, store|
                    store.after_commit { told << which }
                end
            end
            sesam_answer({})
        end
    end
end
