# frozen_string_literal: true

require "test_helper"

# Two tokens made for the same purpose, user, data and millisecond are
# two tokens: spending one (Spent, keyed by the token) leaves the other.
class LinkNonceTest < Minitest::Test
    NOW = Time.utc(2026, 11, 15, 12)

    def tokens = Sesam::Tokens.new("s" * 40)

    def test_two_tokens_of_one_moment_differ
        first, second = Array.new(2) do
            tokens.issue("link", "alice", data: "root", seconds: 60, now: NOW)
        end
        refute_equal first, second, "two tokens of one millisecond are one"
        [first, second].each do |token|
            found = tokens.redeem("link", token, now: NOW)
            assert_equal %w[alice root], [found.name, found.data]
        end
    end
end
