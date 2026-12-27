# frozen_string_literal: true

require "test_helper"

# A public core call given a user's name finds the user whatever the
# case the name is typed in (Users#found!), and refuses a name no user
# has (Users::Error user_unknown) rather than answering as if the user
# held nothing.
class NameResolvedTest < Minitest::Test
    def setup
        @store = TestStore.fresh
        @users = Sesam::Users.new(@store)
        @users.add("bob")
        @keys = Sesam::Passkeys.new(@store)
        @keys.add("bob", id: "c1", public_key: "pk", sign_count: 0,
                         label: "phone")
        @totps = Sesam::Totps.new(@store)
        @totps.enrol("bob", "sealed")
    end

    def test_clearing_another_case_clears_the_user_s_passkeys
        ways = @users.gens("bob").ways
        assert_equal 1, @keys.clear("Bob"), "no passkey cleared for Bob"
        assert_empty @keys.of("bob"), "bob's passkey left"
        refute_equal ways, @users.gens("bob").ways, "ways_gen not renewed"
    end

    def test_another_case_reads_and_removes_the_user_s_own
        assert_equal ["c1"], @keys.of("BOB").map(&:id), "of: none for BOB"
        assert_equal "c1", @keys.find("Bob", "c1")&.id, "find: none for Bob"
        assert_empty @keys.remove("Bob", "c1"), "remove: kept for Bob"
        assert_equal "bob", @totps.of("Bob")&.user, "totp: none for Bob"
        assert_equal 1, @totps.remove("BOB"), "totp: kept for BOB"
    end

    def test_another_case_reads_the_user_s_account
        @users.password!("bob", "a long enough password")
        @users.address!("bob", "192.0.2.7")
        assert @users.password?("Bob"), "password?: none for Bob"
        assert_equal ["192.0.2.7"], @users.addresses_of("BOB"),
                     "addresses: none for BOB"
        assert_equal @users.gens("bob"), @users.gens("Bob"),
                     "gens: none for Bob"
    end

    # Each call refusing a name no user has.
    UNKNOWN = {
        "Passkeys#clear" => ->(t) { t.keys.clear("ghost") },
        "Passkeys#remove" => ->(t) { t.keys.remove("ghost", "c1") },
        "Passkeys#of" => ->(t) { t.keys.of("ghost") },
        "Passkeys#find" => ->(t) { t.keys.find("ghost", "c1") },
        "Totps#remove" => ->(t) { t.totps.remove("ghost") },
        "Totps#of" => ->(t) { t.totps.of("ghost") },
        "Users#password?" => ->(t) { t.users.password?("ghost") },
        "Users#addresses_of" => ->(t) { t.users.addresses_of("ghost") },
        "Users#recovery_withdrawn!" =>
            ->(t) { t.users.recovery_withdrawn!("ghost") }
    }.freeze

    def test_a_name_no_user_has_is_refused
        answered = UNKNOWN.reject do |_call, made|
            made.call(self)
            false
        rescue Sesam::Users::Error => e
            e.said.code == :user_unknown
        end
        assert_empty answered.keys, "answered for a name no user has"
    end

    # A session's check reads the generations of a user who may be
    # gone: none for them, nothing raised.
    def test_the_generations_of_no_user_are_none
        assert_nil @users.gens("ghost"), "gens raised or answered for ghost"
    end

    attr_reader :keys, :totps, :users
end
