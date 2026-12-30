# frozen_string_literal: true

require "cli_support"

# How the command's text is drawn: in colour on a terminal, plain
# elsewhere, and by the application's own View where it has one.
class CLIViewTest < Minitest::Test
    include CLISupport

    ESCAPE = "\e["

    class Terminal < StringIO
        def tty? = true
    end

    # Drawn as an application's other commands are: its own colours and
    # tables, told what each word is.
    class Boxes < Sesam::CLI::View
        def color? = true
        def paint(text, style) = "<#{style}:#{text}>"

        def table(header, rows)
            lines = rows.map { |row| row.map { said(it) }.join("|") }
            [header.join("|"), *lines]
        end

        private

        def said(cell)
            text, style = cell
            style ? paint(text, style) : text.to_s
        end
    end

    class Boxed < AppUsers
        private

        def view = @view ||= Boxes.new(@out)
    end

    def test_plain_where_no_terminal_shows_it
        [%w[list], %w[show alice], %w[key add alice]].each do |words|
            cli(*words)
            refute_includes out, ESCAPE
        end
    end

    def test_in_colour_on_a_terminal_unless_told
        with_env("NO_COLOR" => nil, "TERM" => "xterm") do
            assert_predicate Sesam::CLI::View.new(Terminal.new), :color?
        end
        [{ "NO_COLOR" => "1", "TERM" => "xterm" },
         { "NO_COLOR" => nil, "TERM" => "dumb" }].each do |env|
            with_env(env) do
                refute_predicate Sesam::CLI::View.new(Terminal.new), :color?
            end
        end
    end

    # Coloured, the columns stay where they are plain.
    def test_colour_moves_no_column
        rows = [[["alice", :name], ["yes", :yes]], ["bo", nil]]
        plain, coloured = [false, true].map do |color|
            Sesam::CLI::View.new(@out, color:).table(%w[user password], rows)
        end
        assert_includes coloured.join, ESCAPE
        bare = coloured.map { it.gsub(/\e\[[\d;]*m/, "") }
        assert_equal plain, bare
    end

    def test_an_application_draws_as_it_does_elsewhere
        @users.lock!(@users.add("bob"))
        assert_equal 0, cli("list", klass: Boxed)
        assert_match(/^<name:alice>\|[^|]*\|<yes:yes>$/, out)
        assert_match(/^<name:bob>\|<error:\d{4}[^|]*\|<none:->$/, out)
        cli("key", "add", "alice", klass: Boxed)
        assert_match(/^<secret:\S+>$/, out)
        cli("show", "alice", klass: Boxed)
        assert_match(/^<title:API keys>$/, out)
    end

    # A column no user has anything in is left out of the text, and only
    # there; the names stay though nothing else is known of anyone.
    def test_a_column_nobody_fills_is_not_listed
        @users.remove("alice")
        %w[bob carol].each { @users.add(it) }
        cli("list")
        assert_equal "user\nbob\ncarol\n", out
        @users.lock!("carol")
        cli("list")
        assert_match(/^user +locked since\nbob +-\ncarol +\d{4}-/, out)
        cli("list", "--json")
        assert_equal [nil, false], json.first.values_at("locked_at", "app")
    end

    # An application's View with a helper of the name sesam's has.
    class Celled < Sesam::CLI::View
        def table(header, rows) = [header, *rows].map { |row| cell(row) }

        private

        def cell(row) = row.map { Array(it).first }.join("|")
    end

    def test_an_application_s_helper_is_not_taken_for_sesam_s
        view = Celled.new(@out)
        klass = Class.new(AppUsers) { define_method(:view) { view } }
        assert_equal 0, cli("list", klass:)
        assert_equal "user|password\nalice|yes\n", out
        cli("show", "alice", klass:)
        assert_match(/^app +-$/, out)
    end

    # The first column names the row: kept, whatever it holds.
    def test_the_columns_filled
        view = Sesam::CLI::View.new(@out)
        assert_equal [%w[a c], [[nil, "x"], ["", nil]]],
                     view.filled(%w[a b c], [[nil, [], "x"], ["", "", nil]])
    end

    def test_every_column_is_listed_where_asked
        @users.add("bob")
        cli("list", "--wide")
        assert_match(/^user +locked since +password .* addresses +email$/, out)
        assert_match(/^bob( +-){8}$/, out)
    end

    # A label, a name of the application's: shown, never acted on.
    def test_what_users_wrote_reaches_no_terminal_as_an_order
        @known["alice"] = "a\e[2J\nb"
        cli("list")
        refute_match(/\e/, out)
        assert_match(/a \[2J b$/, out)
    end

    # An application's usage, for the stream it is shown on.
    class Helped < Sesam::CLI::View
        def usage(lines, out) = lines.map { "#{out.tty?} #{it}" }
    end

    class Helping < AppUsers
        private

        def view = @view ||= Helped.new(@out)
        def json_error(_, usage) = JSON.generate(usage.first)
    end

    def test_a_usage_is_drawn_for_the_stream_it_is_shown_on
        @out = StringIO.new
        @err = Terminal.new
        command = Helping.new(store: @store, program: "app user",
                              out: @out, err: @err)
        statuses = [%w[help], %w[ad], %w[ad --json]].map { command.run(it) }
        assert_equal [0, 2, 2], statuses
        assert_match(/\Afalse Usage: app user COMMAND/, out)
        assert_match(/^app user: no command ad\n\ntrue Usage:/, err)
        assert_match(/^"Usage: app user/, err)
    end

    def test_json_is_never_coloured
        cli("list", "--json", klass: Boxed)
        assert_equal "alice", json.first["name"]
        assert_match(/\A\d{4}-\d\d-\d\dT[\d:.]+Z\z/, json.first["created_at"])
    end

    private

    def with_env(given)
        held = given.to_h { |name, _| [name, ENV.fetch(name, nil)] }
        ENV.update(given)
        yield
    ensure
        ENV.update(held)
    end
end
