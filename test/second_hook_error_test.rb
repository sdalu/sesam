# frozen_string_literal: true

require "web_support"

# What the application's own sesam_second_by raises is its own: a
# Users::Error user_unknown from a call of its own (a user it names,
# not the one signing in) is raised as any failure of the application
# is, never taken for the user signing in removed meanwhile and
# answered as a refused sign-in.
class SecondHookErrorTest < Minitest::Test
    include WebSupport

    # A second proof the settings name, so that sesam_second_by is
    # the application's to define (Sesam::Web.bind).
    def setup
        super
        @given = { second: %w[passkey] }
    end

    def test_the_hook_s_user_unknown_is_raised
        users.password!("alice", PASSWORD)
        app.define_method(:sesam_second_by) do |*|
            raise Sesam::Users::Error.new(:user_unknown, name: "nobody")
        end
        error = assert_raises(Sesam::Users::Error,
                              "the hook's error answered as a refusal") do
            call(:post, "/session/password",
                 { name: "alice", password: PASSWORD })
        end
        assert_equal :user_unknown, error.said.code
    end
end
