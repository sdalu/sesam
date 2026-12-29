# frozen_string_literal: true

require "minitest/mock"

require "test_helper"

# A password kept as an scrypt hash, its cost and salt beside it: checked
# in constant time, never kept in clear, and refused when too short.
class PasswordTest < Minitest::Test
    Password = Sesam::Password
    GIVEN = "a long enough password"

    # What sesam's first application kept before sesam: a hash made there
    # (salt sixteen 0x01 bytes) must still check here.
    KEPT = "scrypt$16384$8$1$AQEBAQEBAQEBAQEBAQEBAQ==$" \
           "fvgd++KWMrKEnSJmQQAPku9QVy8iYZLOAZQaTCU1a4s="

    def test_a_hash_kept_before_still_checks
        assert Password.match?(GIVEN, KEPT)
        refute Password.match?("a long enough passwore", KEPT)
    end

    # The suite hashes at a cheaper cost (test_helper.rb): the shipped
    # one is pinned here, and written as it is named.
    def test_the_shipped_cost_is_named_in_its_hash
        assert_equal({ N: 2**14, r: 8, p: 1 }, Password::SHIPPED_COST)
        kept = Password.digest(GIVEN, cost: Password::SHIPPED_COST)
        assert_match(/\Ascrypt\$16384\$8\$1\$[^$]+\$[^$]+\z/, kept)
        assert Password.match?(GIVEN, kept)
    end

    def test_the_hash_names_its_cost_and_holds_no_password
        kept = Password.digest(GIVEN)
        cost = Password::COST.values_at(:N, :r, :p).join("\\$")
        assert_match(/\Ascrypt\$#{cost}\$[^$]+\$[^$]+\z/, kept)
        refute_includes kept, "long enough"
        assert Password.match?(GIVEN, kept)
    end

    def test_two_hashes_of_one_password_differ
        refute_equal Password.digest(GIVEN), Password.digest(GIVEN)
    end

    # A hash is weaker than a cost where it costs less work (N*r*p) or
    # less memory (N), never where it is as strong or stronger.
    def test_a_hash_is_weaker_by_work_or_by_memory_only
        than = { N: 2**12, r: 2, p: 1 }
        { { N: 2**12, r: 1, p: 1 } => true, { N: 2**11, r: 4, p: 1 } => true,
          { N: 2**12, r: 2, p: 1 } => false, { N: 2**13, r: 1, p: 1 } => false,
          { N: 2**12, r: 1, p: 4 } => false }.each do |cost, weaker|
            kept = Password.digest(GIVEN, cost:)
            assert_equal weaker, Password.weaker?(kept, than:), cost.inspect
        end
    end

    # A cost other than today's still checks: it is read from the hash.
    def test_an_older_cost_still_checks
        kept = Password.digest(GIVEN, cost: { N: 2**10, r: 8, p: 1 })
        assert Password.match?(GIVEN, kept)
    end

    # Costs outside the bounds: scrypt takes N below 2^(16r) alone.
    BEYOND = [{ N: 2**9, r: 8, p: 1 }, { N: 2**21, r: 8, p: 1 },
              { N: 2**16, r: 1, p: 1 }, { N: 2**20, r: 1, p: 1 }].freeze

    # Refused where it is configured, before the KDF runs.
    def test_a_cost_out_of_bounds_is_refused
        BEYOND.each do |cost|
            without_kdf(cost) do
                assert_raises(ArgumentError) { Password.digest(GIVEN, cost:) }
            end
        end
    end

    # Refused where a hash kept names it, costing no work.
    def test_a_hash_kept_at_a_cost_out_of_bounds_matches_nothing
        BEYOND.each do |cost|
            kept = ["scrypt", *cost.values, *KEPT.split("$").last(2)].join("$")
            without_kdf(cost) { refute Password.match?(GIVEN, kept) }
            refute Password.weaker?(kept, than: { N: 2**20, r: 16, p: 1 })
        end
    end

    def test_the_most_r_1_takes_is_a_cost
        kept = Password.digest(GIVEN, cost: { N: 2**15, r: 1, p: 1 })
        assert Password.match?(GIVEN, kept)
    end

    def test_nothing_kept_or_garbage_matches_nothing
        [nil, "", "bcrypt$x", "scrypt$n$8$1$AA==$AA==",
         "scrypt$16384$8$1$!!$AA=="].each do |kept|
            refute Password.match?(GIVEN, kept), kept.inspect
        end
    end

    def test_a_short_or_controlled_password_is_refused
        short = Password.refusal("short")
        assert_equal :password_too_short, short.code
        assert_equal({ shortest: 12 }, short.values)
        assert_match(/12 characters/, short.to_s)
        assert_equal :password_control_characters,
                     Password.refusal("#{GIVEN}\n").code
        assert_nil Password.refusal(GIVEN)
    end

    private

    def without_kdf(cost, &)
        OpenSSL::KDF.stub(:scrypt, ->(*, **) { flunk cost.inspect }, &)
    end
end
