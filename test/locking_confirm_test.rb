# frozen_string_literal: true

require "web_support"

# A caller by a key locked by the change they confirm: out of the
# request from there, as one whose sessions it ended is.
class LockingConfirmTest < Minitest::Test
    include WebSupport

    def setup
        super
        users.password!("alice", PASSWORD)
        app.post("/confirm/lock") do
            api = sesam
            api.confirm!(api.body) do |user, store|
                Sesam::Users.new(store).lock!(user)
            end
            api.answer({ user: api.user! })
        end
    end

    def test_a_key_admits_no_more_once_its_user_is_locked
        assert_equal 401, call(:post, "/confirm/lock", { current: PASSWORD },
                               "HTTP_AUTHORIZATION" => "Bearer #{ALICE}")
        assert users.locked?("alice")
    end
end
