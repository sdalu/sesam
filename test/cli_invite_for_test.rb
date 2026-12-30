# frozen_string_literal: true

require "cli_support"

# How long an invitation opens, as the application says (invite_for).
class CLIInviteForTest < Minitest::Test
    include CLISupport

    HOUR = 3600

    # Asked of the application where --for does not say.
    def test_for_as_long_as_the_application_says
        klass = Class.new(AppUsers) do
            define_method(:invite_for) { it ? 3600 : super(it) }
        end
        { %w[invite alice] => 1, %w[add bob] => 168,
          %w[invite alice --for 3h] => 3 }.each do |words, hours|
            assert_equal 0, cli(*words, klass:)
            assert_opens words[1], token, hours * HOUR
        end
    end

    def test_an_answer_that_is_no_length_invites_no_one
        [nil, 0, -1, "1h", 1.5].each do |given|
            klass = Class.new(AppUsers) do
                define_method(:invite_for) { |_| given }
            end
            assert_equal 1, cli("add", "carol", klass:)
            assert_match(/invite_for answered/, err)
            assert_nil @users.named("carol")
        end
    end

    private

    def assert_opens(name, token, seconds)
        invitation = @users.invitation(token)
        assert_equal name, invitation&.user
        assert_in_delta Time.now + seconds, invitation.expires_at, 5
    end
end
