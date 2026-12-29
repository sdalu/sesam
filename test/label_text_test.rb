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

    # What is no text (bytes not valid in its encoding, a control
    # character) is taken out, as from a passkey's label: alike on every
    # store, one keeping such bytes where another refuses them.
    NO_TEXT = { "caf\xE9 1" => "caf 1", "caf\xE9".b => "caf",
                "a\0b\nc" => "abc", "日".encode("UTF-16LE") => "日",
                "\u{1F468}‍\u{1F469}" => "\u{1F468}‍\u{1F469}" }
              .freeze

    def test_a_key_s_label_holds_no_bytes_that_are_no_text
        NO_TEXT.each_key { @users.key("alice", label: it) }
        labels = @users.keys_of("alice").map(&:label)
        assert_equal NO_TEXT.values, labels, "a key's"
        labels = NO_TEXT.keys.map { Sesam::Passkey.label(it) }
        assert_equal NO_TEXT.values, labels, "a passkey's"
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
