# frozen_string_literal: true

require "test_helper"
require "sesam/passkey"

# The label of a key or of a passkey is text, whatever it is given as:
# a Symbol written as it is names a column in SQL.
class LabelTextTest < Minitest::Test
    def setup
        @store = TestStore.fresh
        @users = Sesam::Users.new(@store)
        @users.add("alice")
        @passkeys = Sesam::Passkeys.new(@store)
    end

    def test_a_key_s_label_is_text
        @users.key("alice", label: :digest)
        @users.key("alice", label: "script")
        @users.key("alice")
        assert_equal ["digest", "script", nil],
                     @users.keys_of("alice").map(&:label)
    end

    def test_a_passkey_s_label_is_text
        { "a" => :public_key, "b" => "phone", "c" => nil }.each do |id, label|
            @passkeys.add("alice", id:, public_key: "pk", sign_count: 0, label:)
        end
        labels = %w[a b c].map { @passkeys.find("alice", it).label }
        assert_equal ["public_key", "phone", nil], labels
    end

    # Cut at a space, by its graphemes or its code points, it ends
    # before it.
    def test_a_passkey_s_label_cut_ends_in_no_space
        label = Sesam::Passkey.method(:label)
        assert_equal "a" * 59, label.call("#{"a" * 59} bcd")
        wide = "a#{"́" * 252}"
        assert_equal "#{wide}b", label.call("#{wide}b cd")
    end
end
