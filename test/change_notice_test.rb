# frozen_string_literal: true

require "web_support"

# A Change delivers its own notice: sesam_notify is told its purpose
# once the change is kept, by the Change and not by each route.
# sesam_changed is handed the Change itself
# (name, purpose, proofs, how, client), what an audit row records.
class ChangeNoticeTest < Minitest::Test
    include WebSupport

    NEW = "another long enough password"

    def app
        @app ||= super.tap do |built|
            seen = @seen = []
            built.define_method(:sesam_changed) { |change, _| seen << change }
        end
    end

    def test_sesam_changed_is_handed_the_change
        signed_in_as_alice
        assert_equal 200, change_password
        change = @seen.last
        assert_equal ["alice", :password_set, "password"],
                     [change.name, change.purpose, change.how],
                     "sesam_changed not handed the change"
        assert_equal ["password"], change.proofs.map(&:kind)
        assert_equal "alice", change.client.name
    end

    def test_the_notice_is_told_once
        signed_in_as_alice
        change_password
        notices = @told.select { it == [:notify, "alice", :password_set] }
        assert_equal 1, notices.size, "the notice told other than once"
    end

    private

    def change_password
        call(:put, "/session/password", { current: PASSWORD, password: NEW })
    end
end
