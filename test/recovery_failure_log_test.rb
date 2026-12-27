# frozen_string_literal: true

require "web_support"

# A link that could not be handed over (the application's mailer
# raising) is said on the server's output by the exception's class and
# a random id to find it by, never by its message, which may hold an
# address or the link itself.
class RecoveryFailureLogTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { recovery: true }
        @profiles["alice"] = { email: "alice@example.org" }
    end

    def test_the_class_and_an_id_are_said_not_the_message
        said = failed_with("to alice@example.org: https://x/#t")
        assert_match(/no link for alice: IOError \(id \h{16}\)/, said)
        refute_includes said, "alice@example.org", "the message is said"
    end

    def test_each_failure_has_an_id_of_its_own
        ids = Array.new(2) { failed_with("no mail")[/id (\h+)/, 1] }
        assert_equal 2, ids.uniq.size, "the id is not random"
    end

    private

    # What the server's output says of a hand-over failing with
    # `message`.
    def failed_with(message)
        if app.method_defined?(:sesam_send_invitation, false)
            app.remove_method(:sesam_send_invitation)
        end
        app.define_method(:sesam_send_invitation) { |*| raise IOError, message }
        _, said = capture_io do
            call(:post, "/session/recover", { who: "alice" })
        end
        said
    end
end
