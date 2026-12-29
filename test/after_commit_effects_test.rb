# frozen_string_literal: true

require "web_support"

# What sesam gives beyond the store waits for the commit
# (Store#after_commit): a session given inside a transaction the
# application opened is set only once that transaction keeps its
# writes, and none where it rolls back; a token spent there is kept or
# undone with it.
class AfterCommitEffectsTest < Minitest::Test
    include WebSupport

    def app
        @app ||= super.tap do |built|
            within(built, "sign_in/:name") do
                sesam.sign_in(params["name"], how: "as", by: "admin")
            end
            within(built, "spend") do
                sesam.spend!("email", sesam.body["token"])
            end
        end
    end

    # POST /within/PATH/ENDING: `work` in a transaction of the
    # application's, rolled back where ENDING says "rollback".
    def within(built, path, &)
        built.post("/within/#{path}/:ending") do
            sesam.settings.store do |store|
                store.transaction do
                    instance_exec(&)
                    store.rollback! if params["ending"] == "rollback"
                end
            end
            sesam.answer({})
        end
    end

    def test_a_session_given_in_a_transaction_rolled_back_is_not_set
        call(:post, "/within/sign_in/bruno/rollback", {}, peer: LAN)
        assert_equal 200, last_response.status
        refute_match(/__Host-sesam_session=[^;]/, set_cookie,
                     "a session set by a transaction that kept nothing")
    end

    def test_a_session_given_in_a_transaction_kept_is_set
        call(:post, "/within/sign_in/bruno/commit", {}, peer: LAN)
        assert_match(/__Host-sesam_session=[^;]/, set_cookie,
                     "no session set once the transaction was kept")
    end

    def test_a_spend_in_a_transaction_rolled_back_leaves_the_token_open
        token = email_token
        call(:post, "/within/spend/rollback", { token: }, peer: LAN)
        assert_equal 200, last_response.status, "the spend refused"
        assert_equal 200, call(:post, "/email/confirm", { token: }, peer: LAN),
                     "the token spent by a transaction that kept nothing"
    end

    def test_a_spend_in_a_transaction_kept_spends_the_token
        token = email_token
        call(:post, "/within/spend/commit", { token: }, peer: LAN)
        assert_equal 200, last_response.status, "the spend refused"
        assert_refusal 404, "token_closed",
                       call(:post, "/email/confirm", { token: }, peer: LAN),
                       "the token open after its spend was kept"
    end

    private

    def set_cookie = last_response.headers["set-cookie"].to_s

    def email_token
        call(:post, "/email/ask/bruno", {}, peer: LAN)
        reply.dig("data", "token")
    end
end
