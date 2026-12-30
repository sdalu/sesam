# frozen_string_literal: true

require "test_helper"
require "sesam/import"

# docs/users.md, Importing users, read back out of its Markdown: its
# sample imports a password and a key that then open, and the bounds it
# gives are Password's.
class ImportGuideTest < Minitest::Test
    GUIDE = File.read(File.expand_path("../docs/users.md", __dir__))[
        /^## Importing users\n(.*?)^## /m, 1
    ]
    PASSWORD = "a password from before"
    KEY = "0123456789abcdef0123456789abcdef"

    def setup
        @store = TestStore.fresh
        @users = Sesam::Users.new(@store)
    end

    # The sample, a real hash and digest in place of what stands for one.
    def sample
        GUIDE[/^```ruby\n(.*?)^```/m, 1]
            .sub("scrypt$16384$8$1$SALT$HASH",
                 Sesam::Password.digest(PASSWORD))
            .sub("SHA-256 of the key",
                 OpenSSL::Digest.hexdigest("SHA256", KEY))
    end

    # What the sample calls its store and its users.
    attr_reader :store, :users

    def test_the_sample_imports_what_opens
        assert_equal true, instance_eval(sample, "docs/users.md")
        assert users.password_match?("alice", PASSWORD)
        assert_equal "alice", users.key_owner(KEY)
        assert_equal ["script"], users.keys_of("alice").map(&:label)
    end

    def test_the_bounds_it_gives_are_those_checked
        said = GUIDE[/power of two from (\d+) to (\d+), r and p from 1 to 16/]
        refute_nil said
        bounds = Sesam::Password::BOUNDS
        assert_equal bounds[:N].minmax,
                     said.scan(/\d+/).first(2).map(&:to_i)
        assert_equal [1..16, 1..16], bounds.values_at(:r, :p)
    end
end
