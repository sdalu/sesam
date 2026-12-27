# frozen_string_literal: true

require "test_helper"

# What sesam says, by code: every code it says is in MESSAGES and every
# one there is said, each Message made with exactly the values its
# English names. An application translating sesam reads the same table.
class MessageTest < Minitest::Test
    LIB = File.expand_path("../lib", __dir__)

    # Where a code is given: to a refusal, a Users::Error, a Message, a
    # failed sign-in, a proof's refusal (Proof::Bound), a proof's route
    # not offered (Proof#off).
    SAID = /(?:refuse\(\d+,|Error\.new\(|code:|refusal:|def\ off\ =)
            \s*:([a-z_]+)/x

    def said
        Dir[File.join(LIB, "**", "*.rb")]
            .reject { it.end_with?("sesam/message.rb") }
            .flat_map { File.read(it).scan(SAID).flatten }
            .map(&:to_sym).uniq
    end

    def test_every_code_said_is_in_messages_and_every_one_is_said
        assert_empty said - Sesam::MESSAGES.keys, "said, not in MESSAGES"
        assert_empty Sesam::MESSAGES.keys - said, "in MESSAGES, never said"
    end

    def test_a_message_has_exactly_its_values
        said = Sesam::Message.new(code: :user_unknown, values: { name: "x" })
        assert_equal "no user x", said.to_s
        assert_predicate said.values, :frozen?
        assert_equal %i[name], Sesam::Message.values_of(:user_unknown)
        assert_raises(KeyError) { Sesam::Message.new(code: :nothing) }
        assert_raises(ArgumentError) { Sesam::Message.new(code: :user_unknown) }
        assert_raises(ArgumentError) do
            Sesam::Message.new(code: :passkey_refused, values: { id: 1 })
        end
    end

    # A Users::Error says its Message; its message is the English.
    def test_a_users_error_says_a_message
        error = assert_raises(Sesam::Users::Error) do
            Sesam::Users.name!("no spaces")
        end
        assert_equal :user_name_malformed, error.said.code
        assert_equal({ name: "no spaces" }, error.said.values)
        assert_equal error.said.to_s, error.message
    end
end
