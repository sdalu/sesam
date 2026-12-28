# frozen_string_literal: true

require "test_helper"

# A session's or a token's secret is 32 bytes or more, as a Totp's is:
# a short one or none is refused at once, not used to sign.
class SigningLengthTest < Minitest::Test
    SHORT = [nil, "", "s" * 31, :s,
             12_345_678_901_234_567_890_123_456_789_012].freeze

    def test_a_session_refuses_a_short_secret
        SHORT.each do |secret|
            assert_raises(ArgumentError, "session took #{secret.inspect}") do
                Sesam::Session.new(secret, lifetime: 60, marked_for: 60)
            end
        end
    end

    def test_tokens_refuse_a_short_secret
        SHORT.each do |secret|
            assert_raises(ArgumentError, "tokens took #{secret.inspect}") do
                Sesam::Tokens.new(secret)
            end
        end
    end

    def test_thirty_two_bytes_are_enough
        assert Sesam::Tokens.new("s" * 32)
        assert Sesam::Session.new("é" * 16, lifetime: 60, marked_for: 60)
    end
end
