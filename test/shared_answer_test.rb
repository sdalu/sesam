# frozen_string_literal: true

require "three_fronts"

# An answer the application keeps and answers to every caller (halted
# with, or an application's run) is left as it was by what a request
# writes over it: one caller's session cookie never reaches the next,
# and one frozen whole is answered as any other.
class SharedAnswerTest < Minitest::Test
    include ThreeFronts

    # The ways a route answers a kept answer.
    LEAVING = {
        halt: ->(way, answer) { way.halt.call(answer) },
        run: ->(way, answer) { way.run.call(->(_env) { answer }) }
    }.freeze

    def test_a_kept_answer_carries_no_caller_s_cookie_to_the_next
        each_kept(200, "set-cookie" => %w[pref=1]) do |said, kept|
            got = call("POST", "/", {}, peer: LAN)
            assert_equal ["pref=1", SESSION],
                         masked(got.headers["set-cookie"]), said
            got = call("GET", "/", peer: LAN)
            assert_equal "pref=1", Array(got.headers["set-cookie"]).join, said
            assert_equal %w[pref=1], kept[1]["set-cookie"], said
        end
    end

    def test_a_kept_answer_with_no_cookie_is_given_none
        each_kept(200, {}) do |said, kept|
            got = call("POST", "/", {}, peer: LAN)
            assert_equal SESSION, masked(got.headers["set-cookie"].to_s), said
            assert_nil call("GET", "/", peer: LAN).headers["set-cookie"], said
            assert_equal ["content-type"], kept[1].keys, said
        end
    end

    # A 304's entity headers are taken off the answer, not off the
    # Hash the application keeps.
    def test_a_kept_answer_with_no_body_keeps_its_headers
        each_kept(304, {}, []) do |said, kept|
            got = call("GET", "/", peer: LAN)
            assert_equal [304, nil], [got.status, got.headers["content-type"]],
                         said
            assert_equal ["content-type"], kept[1].keys, said
        end
    end

    private

    # The block given what is tried, said, and the answer kept, on each
    # front, left each way, the answer frozen whole and not.
    def each_kept(status, more, body = ["kept"])
        LEAVING.each do |way, leave|
            [false, true].each do |frozen|
                kept = kept(status, more, body, frozen)
                on_fronts(route(kept, leave)) do |front|
                    yield "#{front}, #{way}, frozen: #{frozen}", kept
                end
            end
        end
    end

    def kept(status, more, body, frozen)
        headers = { "content-type" => "text/plain",
                    **more.transform_values(&:dup) }
        answer = [status, headers, body.dup]
        return answer unless frozen
        headers.each_value(&:freeze)
        answer.each(&:freeze).freeze
    end

    # A POST's caller signed in, then `kept` answered.
    def route(kept, leave)
        lambda do |api, env, way|
            signing = env["REQUEST_METHOD"] == "POST"
            api.sign_in("alice", how: "as", by: api.who) if signing
            leave.call(way, kept)
        end
    end
end
