# frozen_string_literal: true

require "cli_support"

# Users invited: the link printed or handed over, how long it opens, and
# what is left where it could not be handed over.
class CLIInvitationsTest < Minitest::Test
    include CLISupport

    HOUR = 3600

    def test_a_user_added_is_invited_for_a_week
        assert_equal 0, cli("add", "carol")
        assert_opens "carol", token, 7 * 24 * HOUR
    end

    def test_one_with_a_way_in_is_invited_for_a_day
        @users.add("bob")
        Sesam::Passkeys.new(@store).add("bob", id: "c1", public_key: "pk",
                                               sign_count: 0, label: nil)
        %w[alice bob].each do |name|
            assert_equal 0, cli("invite", name.capitalize)
            assert_opens name, token, 24 * HOUR
        end
    end

    def test_for_as_long_as_said
        { "90m" => 1.5, "2h" => 2, "1d12h" => 36, "2w" => 336,
          "1h30" => 1.5, "1d1h05" => 25 + (5 / 60r) }
            .each do |text, hours|
            assert_equal 0, cli("invite", "alice", "--for", text)
            assert_opens "alice", token, hours * HOUR
        end
    end

    def test_a_length_not_read_is_said_as_it_was_typed
        ["0m", "x", "3", "2h!", "-1h", "", "1h5", "1h60", "1d30",
         "1h300", "h30", "x1h30"].each do |text|
            assert_equal 2, cli("invite", "alice", "--for=#{text}"), text
            assert_match(/, not #{text}$/, err)
        end
    end

    def test_one_handed_over_is_not_printed
        @known["alice"] = "alice@example.org"
        assert_equal 0, cli("invite", "alice")
        to, invitation = @sent.first
        assert_equal ["alice@example.org", "alice"], [to, invitation.name]
        refute_includes out, invitation.link
        assert_match(/sent to alice@example.org/, out)
        assert_opens "alice", invitation.link.split("#").last, 24 * HOUR
    end

    def test_as_json_the_link_or_whom_it_was_handed_to
        cli("invite", "alice", "--json")
        assert_equal %w[expires_at link user], json.keys.sort
        @known["alice"] = "alice@example.org"
        cli("invite", "alice", "--json")
        assert_equal "alice@example.org", json["handed"]
        refute json.key?("link")
    end

    # No mail sent, whoever has an address.
    def test_print_hands_it_to_no_one
        @known.default = "x@example.org"
        [%w[add carol], %w[invite alice]].each do |words|
            assert_equal 0, cli(*words, "--print")
            refute_nil @users.invitation(token)
        end
        assert_empty @sent
    end

    # Kept, then handed over, holding no lock meanwhile.
    def test_it_is_handed_over_once_kept
        seen = nil
        users = @users
        klass = Class.new(AppUsers) do
            define_method(:deliver) do |made, store|
                kept = users.invitation(made.link.split("#").last)
                (seen = [store.in_transaction?, kept.user]) && true
            end
        end
        assert_equal 0, cli("add", "carol", klass:)
        assert_equal [false, "carol"], seen
    end

    def test_no_link_said_nothing_is_kept
        bare = Class.new(Sesam::CLI)
        assert_equal 1, cli("add", "carol", klass: bare)
        assert_match(/says no link/, err)
        assert_nil @users.named("carol")
    end

    def test_an_empty_link_is_none
        [nil, "", " "].each do |link|
            klass = Class.new(AppUsers) { define_method(:link) { |*| link } }
            assert_equal 1, cli("add", "carol", klass:)
            assert_match(/link answered nothing/, err)
            assert_nil @users.named("carol")
        end
    end

    def test_a_name_refused_or_taken
        ["al ice", "alice", "Alice", "root"].each do |name|
            assert_equal 1, cli("add", name, reserved: %w[root]), name
        end
        assert_equal %w[alice], @users.names
    end

    def test_an_invitation_withdrawn
        cli("invite", "alice")
        open = token
        assert_equal 0, cli("uninvite", "alice")
        assert_equal "alice's invitation withdrawn\n", out
        assert_nil @users.invitation(open)
    end

    def test_how_many_were_withdrawn
        cli("invite", "alice")
        cli("uninvite", "alice", "--json")
        assert_equal({ "user" => "alice", "withdrawn" => 1 }, json)
        @told.clear
        assert_equal [0, "alice had no open invitation\n"],
                     [cli("uninvite", "alice"), out]
        assert_empty @told, "nothing changed, and it was told"
    end

    private

    def assert_opens(name, token, seconds)
        invitation = @users.invitation(token)
        assert_equal name, invitation&.user
        assert_in_delta Time.now + seconds, invitation.expires_at, 5
    end
end
