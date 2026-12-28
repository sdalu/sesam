# frozen_string_literal: true

require "web_support"

# A helper's refusal of what the application gave it (ArgumentError, as
# README says) reaches the application as itself inside the block of
# a sesam.confirm! given kind: too, on either store: the change's
# transaction rolls back and re-raises it, never as the store's
# database error.
class HelperRefusalTest < Minitest::Test
    include WebSupport

    def setup
        super
        signed_in_as_alice
    end

    def app
        @app ||= super.tap do |built|
            built.post("/own/refused/:what") do
                what = params["what"]
                sesam.confirm!(sesam.body, kind: :noted) do
                    HelperRefusalTest.refused(self, what)
                end
                sesam.answer({})
            end
        end
    end

    # The helper call `what` names, each given what it refuses.
    def self.refused(route, what)
        case what
        when "spend" then route.sesam.spend!("email", "x",
                                             kind: :password_set)
        when "token" then route.sesam.token("bad word", "alice")
        when "link" then route.sesam.link("alice", by: "a b")
        end
    end

    def test_sesam_spend_with_a_kind_of_sesam_s_raises_argument_error
        assert_refused("spend")
    end

    def test_sesam_token_with_a_bad_purpose_raises_argument_error
        assert_refused("token")
    end

    def test_sesam_link_with_a_bad_by_raises_argument_error
        assert_refused("link")
    end

    private

    def assert_refused(what)
        raised = assert_raises(StandardError) do
            call(:post, "/own/refused/#{what}", { current: PASSWORD })
        end
        assert_instance_of ArgumentError, raised,
                           "refused as #{raised.class}, not ArgumentError"
    end
end
