# frozen_string_literal: true

require "cli_support"

# Each command on a user and their ways in: what it leaves in the store,
# what it says, and the change the application is told, in its
# transaction.
class CLICommandsTest < Minitest::Test
    include CLISupport

    def test_the_users_listed
        @known["alice"] = "alice@example.org"
        @users.add("bob")
        held
        assert_equal 0, cli("list")
        assert_match(/^user +password +passkeys +app +keys +addresses/, out)
        assert_match(/^alice +yes +1 +yes +1 .*alice@example.org$/, out)
        assert_match(/^bob( +-){6}$/, out)
        assert_empty @told
    end

    def test_no_user_yet
        @users.remove("alice")
        assert_equal [0, "no user yet\n"], [cli("list"), out]
        assert_equal [0, []], [cli("list", "--json"), json]
    end

    def test_a_user_shown_whole_by_any_case
        held
        assert_equal 0, cli("show", "ALICE", "--json")
        said = json
        labels = %w[keys passkeys].map { said.dig(it, 0, "label") }
        assert_equal ["alice", %w[backup phone], ["192.0.2.7"]],
                     [said["name"], labels, said["addresses"]]
        refute_includes out, "public_key"
        cli("show", "alice")
        assert_match(/^API keys\nid +added +label\n\d+ .*backup$/, out)
    end

    def test_a_user_removed
        held
        assert_equal 0, cli("remove", "Alice", "--json")
        assert_equal [{ "user" => "alice", "removed" => true }, nil, 0],
                     [json, @users.named("alice"), @store.count(:passkeys)]
        assert_equal [%w[remove alice]], changes
    end

    def test_a_key_made_is_shown_once
        assert_equal 0, cli("key", "add", "alice", "--label", "backup")
        secret = out.lines[1].chomp
        assert_equal "alice", @users.key_owner(secret)
        refute_includes @told.inspect, secret
        cli("key", "list", "alice")
        assert_match(/^\d+ .*backup$/, out)
        refute_includes out, secret
    end

    def test_a_key_removed
        @users.key("alice")
        id = @users.keys_of("alice").first.id.to_s
        assert_equal 0, cli("key", "remove", "alice", id)
        assert_empty @users.keys_of("alice")
        assert_equal({ id: }, @told.last.first.about)
        assert_equal 1, cli("key", "remove", "alice", id)
    end

    # Told by the number it is, however it was written.
    def test_a_key_is_told_by_its_number
        @users.key("alice")
        id = @users.keys_of("alice").first.id
        assert_equal 0, cli("key", "remove", "alice", "00#{id}")
        assert_equal({ id: id.to_s }, @told.last.first.about)
    end

    def test_a_security_key_is_said_so
        passkeys.add("alice", id: "k", public_key: "pk", sign_count: 0,
                              label: "blue", discoverable: false)
        cli("passkey", "list", "alice")
        assert_match(/^k +\S+ +- +security key +blue$/, out)
    end

    # An id may begin with a dash.
    def test_a_passkey_listed_and_removed
        passkeys.add("alice", id: "-c1", public_key: "pk", sign_count: 0,
                              label: "phone")
        assert_equal 0, cli("passkey", "list", "alice")
        assert_match(/^-c1 +\S+ +- +passkey +phone$/, out)
        assert_equal 1, cli("passkey", "remove", "alice", "-c2")
        assert_equal "app user: alice has no passkey -c2\n", err
        assert_equal 0, cli("passkey", "remove", "alice", "-c1")
        assert_empty passkeys.of("alice")
        assert_equal [["passkey remove", "alice"]], changes
    end

    def test_an_authenticator_app_removed
        held
        assert_equal 0, cli("app", "remove", "alice")
        assert_equal 0, @store.count(:totps)
        assert_equal 1, cli("app", "remove", "alice")
        assert_match(/alice has no authenticator app/, err)
        assert_equal [["app remove", "alice"]], changes
    end

    # Their sessions, and what others hold in their name.
    def test_signed_out_everywhere
        held
        before = @users.gens("alice")
        assert_equal 0, cli("signout", "alice")
        after = @users.gens("alice")
        refute_equal before.sessions, after.sessions
        refute_equal before.given, after.given
        assert_equal 1, @store.count(:passkeys)
    end

    def test_signed_out_and_their_passkeys_gone
        held
        assert_equal 0, cli("signout", "alice", "--passkeys")
        assert_equal 0, @store.count(:passkeys)
        assert_match(/1 passkey\(s\) removed/, out)
    end

    private

    def passkeys = Sesam::Passkeys.new(@store)

    # alice with one of each way in, and an address.
    def held
        @users.key("alice", label: "backup")
        passkeys.add("alice", id: "c1", public_key: "pk", sign_count: 0,
                              label: "phone")
        Sesam::Totps.new(@store).enrol("alice", "sealed")
        @users.address!("alice", "192.0.2.7")
    end
end
