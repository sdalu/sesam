# frozen_string_literal: true

require "test_helper"

# A passkey and an authenticator app are a user's under the name as
# Users keeps it, whatever its case when given, as Users#named finds
# it; one for no user is refused. And an invitation whose block rolls
# it back (a mail that could not be sent) is no invitation: nil, not
# a token that opens nothing.
class NameKeptTest < Minitest::Test
    def setup
        @store = TestStore.fresh
        @users = Sesam::Users.new(@store)
        @users.add("alice")
    end

    def test_a_passkey_is_kept_under_the_name_as_kept
        Sesam::Passkeys.new(@store).add("ALICE", id: "c1", public_key: "pk",
                                                 sign_count: 0, label: nil)
        assert_equal ["alice"], @store.all(:passkeys).map { it[:user] },
                     "the passkey is kept under the name as given"
    end

    def test_a_passkey_for_no_user_is_refused
        assert_raises(Sesam::Passkeys::Error) do
            Sesam::Passkeys.new(@store).add("carol", id: "c1",
                                                     public_key: "pk",
                                                     sign_count: 0, label: nil)
        end
    end

    def test_an_app_is_kept_under_the_name_as_kept
        Sesam::Totps.new(@store).enrol("Alice", "sealed")
        assert_equal ["alice"], @store.all(:totps).map { it[:user] },
                     "the app is kept under the name as given"
    end

    def test_an_app_for_no_user_is_refused
        assert_raises(Sesam::Totps::Error) do
            Sesam::Totps.new(@store).enrol("carol", "sealed")
        end
    end

    def test_an_invitation_rolled_back_is_nil
        token = @users.invite("alice") { @store.rollback! }
        assert_nil token, "a token is given for an invitation not kept"
        assert_equal 0, @store.count(:invites)
    end
end
