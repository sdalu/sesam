# frozen_string_literal: true

require "web_support"

# A name holds 48 characters at most, a UUID with its dashes among them,
# whatever is asked of its user; and stays shorter than the digest an
# address typed is counted by (ThrottleKeys#try_key), so that no name is
# ever one.
class NameLengthTest < Minitest::Test
    include WebSupport

    LONGEST = "a#{"0" * 47}".freeze
    UUID = "1ae926bb-93d2-44ac-8f8b-c7bdf07d7926"

    def test_the_longest_name_signs_in
        [LONGEST, UUID].each do |name|
            users.add(name)
            users.password!(name, PASSWORD)
            assert_equal 200, call(:post, "/session/password",
                                   { name: name.upcase, password: PASSWORD })
            assert_equal 200, call(:get, "/session")
            assert_equal name, reply.dig("data", "name")
        end
    end

    def test_one_longer_is_refused_saying_so
        failed = assert_raises(Sesam::Users::Error) { users.add("#{LONGEST}0") }
        assert_equal :user_name_malformed, failed.said.code
        assert_includes failed.message, "(48 at most)"
        assert_nil users.named("#{LONGEST}0")
    end

    def test_a_digest_is_no_name
        refute_match Sesam::Users::NAME, OpenSSL::Digest.hexdigest("SHA256", "")
    end
end
