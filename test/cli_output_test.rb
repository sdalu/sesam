# frozen_string_literal: true

require "cli_support"

# A secret nobody saw opens nothing: an output that cannot be written
# (a pipe closed, a disk full) is a failure, the link or the key made
# taken back; and what the text is made of.
class CLIOutputTest < Minitest::Test
    include CLISupport

    # Buffered as a pipe is: the write goes well, the flush fails.
    class Closed < StringIO
        def flush = raise(Errno::EPIPE)
    end

    # What it knows of a user, as an application may hold it.
    class Holding < AppUsers
        KNOWN = { "groups" => %w[admin staff], "seen" => Time.at(0).freeze,
                  "password" => "theirs", "none" => nil }.freeze

        private

        def details(_name, _store) = KNOWN
    end

    def test_a_link_nobody_saw_is_withdrawn
        assert_equal [1, 0], [closed("invite", "alice"), @store.count(:invites)]
        assert_equal %w[invite uninvite], changes.map(&:first)
    end

    def test_one_handed_over_is_not
        @known["alice"] = "alice@example.org"
        assert_equal [1, 1], [closed("invite", "alice"), @store.count(:invites)]
    end

    def test_a_key_nobody_saw_is_removed
        kept = @users.key("alice", label: "kept")
        assert_equal 1, closed("key", "add", "alice")
        assert_equal ["kept"], @users.keys_of("alice").map(&:label)
        assert_equal "alice", @users.key_owner(kept)
        assert_equal ["key add", "key remove"], changes.map(&:first)
    end

    # Taken back though the audit refuses to be told.
    def test_a_key_nobody_saw_is_removed_whatever_is_said
        klass = Class.new(AppUsers) do
            define_method(:changed) do |change, _|
                raise Sesam::CLI::Error, "the audit" if
                    change.command == "key remove"
            end
        end
        assert_equal 1, closed("key", "add", "alice", klass:)
        assert_empty @users.keys_of("alice")
        assert_match(/Broken pipe/, @err.string)
    end

    # Bytes an application holds: "?" in JSON as in a table.
    def test_bytes_that_are_no_text_are_shown_in_json_too
        klass = Class.new(AppUsers) do
            define_method(:details) { |*| { "n\xE9" => ["\xE9t\xE9"] } }
        end
        assert_equal 0, cli("list", "--json", klass:)
        assert_equal({ "n?" => ["?t?"] }, json.first["details"])
    end

    def test_what_is_known_of_a_user_as_it_is_held
        assert_equal 0, cli("list", klass: Holding)
        assert_match(/admin, staff/, out)
        cli("show", "alice", klass: Holding)
        assert_match(/^password +yes$/, out)
        assert_match(/^password +theirs$/, out)
    end

    def test_what_is_known_of_a_user_in_json_and_colour
        cli("show", "alice", "--json", klass: Holding)
        assert_equal "1970-01-01T00:00:00.000Z", json.dig("details", "seen")
        view = Sesam::CLI::View.new(@out, color: true)
        lines = view.table(["groups"], [[%w[admin staff]]])
        assert_match(/admin, staff/, lines.last)
    end

    def test_what_is_refused_reaches_no_terminal_as_an_order
        cli("show", "a\e[2J")
        refute_includes err, "\e"
        @known["alice"] = "x\e[2J@example.org"
        cli("invite", "alice")
        refute_includes out, "\e"
    end

    # The system's failures are said, not raised.
    def test_a_failure_of_the_system_is_said
        klass = Class.new(AppUsers) do
            define_method(:opened) { |_| raise Errno::EACCES, "users.db" }
        end
        assert_equal 1, cli("list", klass:)
        assert_match(/Permission denied - users.db/, err)
    end

    private

    # The command's status, its output closed.
    def closed(*words, klass: AppUsers)
        command = klass.new(store: @store, out: Closed.new,
                            err: @err = StringIO.new)
        command.mailbox = @sent
        command.told = @told
        command.known = @known
        command.run(words)
    end
end
