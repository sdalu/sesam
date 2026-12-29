# frozen_string_literal: true

require "test_helper"

# A cookie or a token arrives as whatever bytes a client sent: one that
# is not the wire alphabet (base64url, a dot between) reads as nothing,
# before any split, and never raises.
class SignedWireTest < Minitest::Test
    KEY = "k" * 32
    NOW = Time.at(1_900_000_000)
    OFFERED = ["\xff", "\xff.\xff", "ab\xffcd.efg", "a\x00.b", "\x00"].freeze

    def test_a_stamp_not_of_the_wire_alphabet_reads_as_nothing
        OFFERED.each do |offered|
            assert_nil Sesam::Signed.opened(offered.dup, NOW, KEY),
                       "#{offered.dump} was not refused as nothing"
        end
    end

    def test_a_cookie_not_of_the_wire_alphabet_is_no_session
        session = Sesam::Session.new("s" * 40, lifetime: 3600)
        %w[%FF %FF.%FF %00 a%00.b].each do |cookie|
            env = { "HTTP_COOKIE" => "__Host-sesam_session=#{cookie}" }
            assert_nil session.held_from(env, "/", now: NOW),
                       "#{cookie} was not refused as no session"
        end
    end

    def test_a_token_not_of_the_wire_alphabet_is_none
        tokens = Sesam::Tokens.new("s" * 40)
        OFFERED.each do |offered|
            assert_nil tokens.read("ceremony.sign_in", offered.dup,
                                   store: TestStore.fresh, now: NOW),
                       "#{offered.dump} was not refused as no token"
        end
    end
end
