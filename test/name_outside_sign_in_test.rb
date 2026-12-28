# frozen_string_literal: true

require "delegate"

require "web_support"

# A name outside Users::NAME signs nobody in, even on a store whose
# comparison pads trailing spaces (MySQL's PAD SPACE collations): it is
# counted where every such name is ("?"), and no right sign-in by it
# clears that count.
class NameOutsideSignInTest < Minitest::Test
    include WebSupport

    # A store comparing a user's name_key as a PAD SPACE collation
    # does: trailing spaces ignored.
    class PadSpace < SimpleDelegator
        def first(table, **equal)
            return super unless table == :users && equal[:name_key]
            super(table, **equal, name_key: equal[:name_key].sub(/ +\z/, ""))
        end
    end

    def setup
        super
        @store = PadSpace.new(@store)
        users.password!("alice", PASSWORD)
    end

    def test_a_name_with_a_trailing_space_signs_no_one_in
        4.times { sign_in("x y", PASSWORD) }
        assert_refusal 403, "sign_in_refused",
                       sign_in("alice ", PASSWORD),
                       "a name outside NAME signed in"
        assert_refusal 429, "too_many_tries",
                       sign_in("x y", PASSWORD),
                       "a sign-in by a name outside NAME cleared its count"
    end

    private

    def sign_in(name, password)
        call(:post, "/session/password", { name:, password: })
    end
end
