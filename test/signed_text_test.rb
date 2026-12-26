# frozen_string_literal: true

require "rack"

require "test_helper"

# What a stamp carries reads back as text: UTF-8, and nothing that is
# not valid UTF-8, so no name a session or a token gives is binary.
class SignedTextTest < Minitest::Test
    KEY = "k" * 32
    LATER = Time.at(2_000_000_000)
    NOW = Time.at(1_900_000_000)

    def test_a_value_reads_back_as_utf8
        value = Sesam::Signed.unstamp(Sesam::Signed.stamp("zoé", LATER, KEY),
                                      NOW, KEY)
        assert_equal "zoé", value
        assert_equal Encoding::UTF_8, value.encoding, "the value is binary"
    end

    def test_a_value_not_utf8_is_refused
        stamped = Sesam::Signed.stamp("\xff\xfe".b, LATER, KEY)
        assert_nil Sesam::Signed.unstamp(stamped, NOW, KEY),
                   "a value not UTF-8 was taken"
    end

    def test_a_session_s_name_and_by_are_text
        session = Sesam::Session.new("s" * 40, lifetime: 3600)
        gens = Sesam::Users::Gens.new(sessions: "s" * 16, given: "g" * 16,
                                      ways: "w" * 16)
        value = session.cookie_for("zoé", "/", how: "as", by: "rené",
                                               gens:, now: NOW)[:value]
        held = session.held_from({ "HTTP_COOKIE" => "sesam_session=#{value}" },
                                 now: NOW)
        assert_equal [Encoding::UTF_8] * 2, [held.name, held.by].map(&:encoding)
    end

    def test_a_token_s_user_is_text
        tokens = Sesam::Tokens.new("s" * 40)
        store = TestStore.fresh
        token = tokens.issue("ceremony.sign_in", "zoé", store:, now: NOW)
        found = tokens.read("ceremony.sign_in", token, store:, now: NOW)
        assert_equal Encoding::UTF_8, found.user.encoding
    end
end
