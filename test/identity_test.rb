# frozen_string_literal: true

require "web_support"

# An authenticated identity (Sesam::Identity): what verified the user
# says their name and generations are, as read where it verified, and
# a session is given under those, never under generations read again
# after. The caller admitted keeps theirs, and a confirmation or a
# change compares them with the user's row: an account replaced or
# reset meanwhile is not the one the caller proved.
class IdentityTest < Minitest::Test
    include WebSupport

    # A second proof the settings name, so that second_by is
    # the application's to define (the Endpoint).
    def setup
        super
        @given = { second: %w[passkey] }
    end

    def app
        @app ||= super.tap do |built|
            # Alice's sessions ended between her password's check and
            # her session's issue (second_by runs between them).
            built.test_hooks.define_method(:second_by) do |ctx, name, *|
                ctx.settings.with_users { it.end_sessions!(name) }
                []
            end
            replaced(built)
        end
    end

    # Alice's account removed and added again, passwordless, after the
    # gate admitted her session, then a confirmation asked.
    def replaced(built)
        built.post("/replaced/:block") do
            sesam.settings.with_users do |users|
                users.remove("alice")
                users.add("alice")
            end
            block = params["block"] == "yes" ? -> {} : nil
            sesam.answer({ name: sesam.confirm!(sesam.body, &block) })
        end
    end

    def test_a_reset_after_the_check_gives_no_session_of_the_new_gens
        signed_in_as_alice
        assert_equal 200, last_response.status
        assert_refusal 401, "sign_in_required",
                       call(:get, "/secret"),
                       "a session given under generations read after the check"
    end

    def test_a_change_against_a_replaced_account_is_a_conflict
        assert_replaced("yes")
    end

    def test_a_confirmation_against_a_replaced_account_is_a_conflict
        assert_replaced("no")
    end

    private

    def assert_replaced(block)
        users.password!("alice", PASSWORD)
        signed_in = cookie_env("alice")
        assert_equal 409, call(:post, "/replaced/#{block}", {}, **signed_in),
                     "confirmed against an account the session never proved"
        assert_equal "change_conflict", reply["code"]
    end
end
