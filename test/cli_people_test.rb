# frozen_string_literal: true

require "cli_support"

# The addresses users are known at, and a listing while users go.
class CLIPeopleTest < Minitest::Test
    include CLISupport

    # bob removed by another while alice is listed.
    class Removing < AppUsers
        private

        def details(name, store)
            Sesam::Users.new(store).remove("bob") if name == "alice"
            {}
        end
    end

    def test_an_address_known_listed_and_forgotten
        assert_equal 0, cli("address", "add", "alice", "192.0.2.7")
        assert_equal 0, cli("address", "list", "--json")
        assert_equal [{ "address" => "192.0.2.7", "user" => "alice" }], json
        assert_equal 0, cli("address", "remove", "alice", "192.0.2.7")
        assert_equal [0, "no address known\n"],
                     [cli("address", "list", "alice"), out]
    end

    # One user's at a time: whose it was is said, and the address as
    # kept.
    def test_an_address_taken_from_another_is_said
        @users.add("bob")
        cli("address", "add", "alice", "192.0.2.7")
        assert_equal 0, cli("address", "add", "bob", "::ffff:192.0.2.7")
        assert_equal "bob is known at 192.0.2.7, alice no longer\n", out
        assert_equal({ address: "192.0.2.7", from: "alice" },
                     @told.last.first.about)
        cli("address", "add", "bob", "192.0.2.7", "--json")
        refute json.key?("from")
    end

    # A user removed as the listing runs is left out of it.
    def test_a_user_gone_meanwhile_ends_no_listing
        @users.add("bob")
        assert_equal 0, cli("list", klass: Removing)
        refute_match(/bob/, out)
        assert_match(/^alice/, out)
    end

    # bob's superior unknown is no reason to say there is no bob.
    def test_a_failure_of_the_application_s_leaves_no_one_out
        @users.add("bob")
        klass = Class.new(AppUsers) do
            define_method(:details) do |name, store|
                Sesam::Users.new(store).found!("zed") if name == "bob"
            end
        end
        assert_equal [1, ""], [cli("list", klass:), out]
        assert_match(/no user zed/, err)
    end
end
