# frozen_string_literal: true

require "web_support"

# A change is of the user its caller was admitted as: their sessions
# ended while it is proved, or what others hold on their behalf, each
# alone refuses it (409 change_conflict) with nothing of it kept. The
# hook confirm_by runs then: the caller admitted, the change not made.
class ChangeMeanwhileTest < Minitest::Test
    include WebSupport

    { sessions: :end_sessions!, given: :end_given! }.each do |what, ended|
        define_method("test_#{what}_ended_meanwhile_refuse_the_change") do
            signed_in_as_alice
            hooks.define_method(:confirm_by) do |ctx, name, *|
                ctx.settings.with_users { it.public_send(ended, name) }
                %w[password]
            end
            assert_refusal 409, "change_conflict", changed,
                           "a change was kept over #{ended}"
            assert users.password_match?("alice", PASSWORD),
                   "the password was changed"
        end
    end

    private

    def changed
        call(:put, "/session/password",
             { current: PASSWORD, password: "another long password" })
    end
end
