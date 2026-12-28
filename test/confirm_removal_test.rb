# frozen_string_literal: true

require "web_support"

# An application's own change confirmed by sesam.confirm! with a
# `kind` may remove its user (Users#remove), which takes their
# invitations with them: it is answered as a change that keeps the user
# is, never as a failure, and the kind is told once it is kept, the
# user's name being all the notice carries.
class ConfirmRemovalTest < Minitest::Test
    include WebSupport

    def setup
        super
        signed_in_as_alice
        users.invite("alice", recovery: true)
    end

    def test_a_change_with_a_kind_may_remove_its_user
        assert_equal 200, removed, "a change removing its user not answered"
        refute users.exists?("alice"), "the user removed is still there"
    end

    def test_a_change_removing_its_user_is_told
        removed
        assert_equal 1, @told.count([:notify, "alice", :account_removed]),
                     "the removal not told once"
    end

    def app
        @app ||= super.tap do |built|
            built.delete("/own/account") do
                sesam.confirm!(sesam.body,
                               kind: :account_removed) do |user, store|
                    sesam.settings.users_in(store).remove(user)
                end
                sesam.answer({})
            end
        end
    end

    private

    def removed = call(:delete, "/own/account", { current: PASSWORD })
end
