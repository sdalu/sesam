# frozen_string_literal: true

require "test_helper"

# A stored hash is read strictly: exactly the fields sesam writes, its
# cost in plain decimal, and a value the KDF refuses matches nothing
# rather than raising out of match?.
class PasswordParseTest < Minitest::Test
    Password = Sesam::Password
    GIVEN = "a long enough password"
    SALT = "AQEBAQEBAQEBAQEBAQEBAQ=="
    HASH = "fvgd++KWMrKEnSJmQQAPku9QVy8iYZLOAZQaTCU1a4s="

    def kept(n = "16384", r = "8", p = "1")
        ["scrypt", n, r, p, SALT, HASH].join("$")
    end

    def test_the_fields_written_are_the_fields_read
        assert Password.match?(GIVEN, kept)
        refute Password.match?(GIVEN, "#{kept}$more"), "an extra field read"
    end

    def test_the_cost_is_plain_decimal
        ["0x4000", "+16384", " 16384", "016384", "16_384"].each do |n|
            refute Password.match?(GIVEN, kept(n)), "N #{n.inspect} read"
        end
    end

    def test_a_cost_the_kdf_refuses_matches_nothing
        [kept("3"), kept("16384", "0"), kept("16384", "8", "0")].each do |bad|
            assert_equal false, Password.match?(GIVEN, bad), bad
        end
    end
end
