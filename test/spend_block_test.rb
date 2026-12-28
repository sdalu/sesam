# frozen_string_literal: true

require "web_support"

# sesam_spend! given a block: the token's spend and the block, given
# the store and the token found, in one transaction, so that a block
# refusing (raising) leaves the token open; and a token bound to a
# revision of the application's (its data) is refused by the block
# once a newer one was asked, as README's email change does.
class SpendBlockTest < Minitest::Test
    include WebSupport

    def app
        @app ||= super.tap do |built|
            seen = @seen = []
            built.post("/email/apply") do
                found = sesam_spend!("email", sesam_body["token"]) do |held, at|
                    seen << [at.data, held.in_transaction?]
                    sesam_refuse(409, :change_conflict) if at.data == "stale"
                end
                sesam_answer({ email: found.data })
            end
        end
    end

    def test_the_block_runs_in_the_spend_s_transaction
        token = email_token("fresh")
        assert_equal 200, call(:post, "/email/apply", { token: }, peer: LAN)
        assert_equal [["fresh", true]], @seen,
                     "the block not run in the spend's transaction"
        assert_refusal 404, "token_closed",
                       call(:post, "/email/apply", { token: }, peer: LAN)
    end

    def test_a_block_refusing_leaves_the_token_open
        token = email_token("stale")
        assert_refusal 409, "change_conflict",
                       call(:post, "/email/apply", { token: }, peer: LAN)
        assert_equal 200, call(:post, "/email/confirm", { token: }, peer: LAN),
                     "the token spent though its block refused"
    end

    private

    def email_token(data)
        call(:post, "/email/ask/bruno?data=#{data}", {}, peer: LAN)
        reply.dig("data", "token")
    end
end
