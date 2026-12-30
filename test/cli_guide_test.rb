# frozen_string_literal: true

require "cli_samples"

# docs/command.md, read back out of its Markdown: its table is the
# commands, its samples run as they are written, and what it says an
# application may define is what it may.
class CLIGuideTest < Minitest::Test
    include CLISamples

    ROW = /^\| `([a-z ]+?)((?: \[?[A-Z]+\]?)*)` \| (.+?) \|$/

    def setup
        super
        @db = Sequel.sqlite
        Sesam.migrate(@db)
        { emails: %i[user address], audit: %i[who what] }.each do |table, held|
            @db.create_table(table) { held.each { |name| String(name) } }
        end
        @store = Sesam::SequelStore.new(@db)
        @users = Sesam::Users.new(@store)
    end

    def test_the_table_is_the_commands
        table = GUIDE[/^## The commands\n(.*?)^- /m, 1]
        said = table.scan(ROW).map { |row| row.map(&:strip) }
        commands = Sesam::CLI.commands.values
        assert_equal commands.map { [it.words, it.operands, it.does] }, said
    end

    def test_the_methods_named_are_the_hooks
        part = GUIDE[/^## What the application says\n(.*?)^## /m, 1]
        named = part.scan(/^- `(\w+)/).flatten.map(&:to_sym)
        assert_equal Sesam::CLI::HOOKS.drop(1).sort, named.sort
    end

    def test_the_least_an_application_writes
        assert_equal 0, cli("add", "carol", klass: made(0, :AppUsers))
        assert_equal "carol", @users.invitation(token).user
        assert_match(%r{https://app.example.org/welcome#}, out)
    end

    def test_an_application_s_own
        klass = made(0, 1, :HouseUsers)
        assert_equal 0, cli("add", "carol", "--email", "c@x", klass:)
        assert_equal 0, cli("show", "Carol", klass:)
        assert_match(/^email +c@x$/, out)
        assert_equal 0, cli("log", "CAROL", klass:)
        assert_match(/^who +what\ncarol +add$/, out)
        assert_equal 2, cli("address", "list", klass:)
    end

    # Told of an invitation withdrawn, of a user removed: the address
    # kept once, and gone with its user.
    def test_an_application_s_own_when_a_mail_fails
        klass = Class.new(made(0, 1, :HouseUsers)) do
            define_method(:deliver) { |*| raise IOError, "no mail server" }
        end
        assert_equal 1, cli("add", "carol", "--email", "c@x", klass:)
        assert_equal [%w[add uninvite], ["c@x"]],
                     [@db[:audit].select_map(:what),
                      @db[:emails].select_map(:address)]
        cli("remove", "carol", klass:)
        assert_equal 0, @db[:emails].count
    end

    # Taken back though the application refuses to be told.
    def test_a_program_s_key_not_shown_nor_told
        klass = Class.new(made(0, 2, :ProgramUsers)) do
            define_method(:changed) do |change, _|
                raise Sesam::CLI::Error, "audit" if change.command =~ /remove/
            end
        end
        assert_equal 1, unseen(klass)
        assert_equal [0, 0], [@users.names.size, @db[:user_keys].count]
    end

    def test_a_program_s_key
        klass = made(0, 2, :ProgramUsers)
        assert_equal 0, cli("program", "add", "Backup", "--json", klass:)
        name = json["user"]
        assert_equal name, @users.key_owner(json["key"])
        assert_equal "Backup", @users.keys_of(name).first.label
        assert_equal 0, @db[:invites].count
    end

    def test_a_program_removed_and_no_one_else
        klass = made(0, 2, :ProgramUsers)
        %w[program-1 carol].each { @users.add(it) }
        assert_equal 1, cli("program", "remove", "carol", klass:)
        assert_equal 0, cli("program", "remove", "PROGRAM-1", klass:)
        assert_equal %w[carol], @users.names
    end

    # A key nobody was shown leaves no program.
    def test_a_program_s_key_not_shown
        assert_equal 1, unseen(made(0, 2, :ProgramUsers))
        assert_empty @users.names
    end

    def test_an_application_s_colours
        view = made(0, 3, :HouseView)
        assert_equal Sesam::CLI::View::STYLES.keys, view::COLOURS.keys
        assert_equal "\e[96malice\e[0m",
                     view.new(@out, color: true).paint("alice", :name)
        assert_equal ["Usage: x"], view.new(@out).usage(["Usage: x"], @out)
        @users.add("alice")
        assert_equal 0, cli("list", klass: made(0, 3, :PaintedUsers))
    end

    def test_an_application_s_json
        klass = made(0, 4, :JsonUsers)
        assert_equal 0, cli("list", "--json", klass:)
        assert_equal({ "format" => 1, "data" => [] }, json)
        assert_equal 1, cli("show", "zed", "--json", klass:)
        assert_equal({ "error" => "no user zed" }, JSON.parse(err))
        assert_equal 2, cli("ad", "--json", klass:)
        assert_equal %w[error usage], JSON.parse(err).keys
    end

    # What the guide gives a command to be written with is there.
    def test_what_a_command_is_written_with
        part = GUIDE[/^## Writing a command\n(.*?)^## /m, 1]
        named = part.scan(/^- `(\w+)\(/).flatten.map(&:to_sym)
        assert_includes named, :shown_or
        named.each do |name|
            assert Sesam::CLI.private_method_defined?(name), name
        end
    end

    private

    # A program added by `klass`, its output closed: the status.
    def unseen(klass)
        out = StringIO.new
        out.define_singleton_method(:flush) { raise Errno::EPIPE }
        klass.new(store: @store, out:, err: StringIO.new)
             .run(%w[program add Backup])
    end
end
