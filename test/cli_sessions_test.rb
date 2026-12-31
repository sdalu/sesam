# frozen_string_literal: true

require "cli_support"

# The sessions kept in the store swept from the command: those past
# their end, anyone's, and no other.
class CLISessionsTest < Minitest::Test
    include CLISupport

    def setup
        super
        @users.add("bruno")
        kept("alice", "a1", -60)
        kept("alice", "a2", 3600)
        kept("bruno", "b1", -60)
    end

    def test_those_lapsed_go_whoever_s_and_no_other
        assert_equal [0, "2 lapsed sessions removed\n"], [sweep, out]
        assert_equal ["a2"], ids
        assert_equal [0, "0 lapsed sessions removed\n"], [sweep, out]
        assert_equal ["a2"], ids
    end

    def test_in_json_and_told_to_no_one
        sweep("--json")
        assert_equal({ "lapsed" => 2 }, json)
        assert_empty @told
    end

    # By the command's clock, as every other command: lapsed from the
    # very millisecond on, not the one before.
    def test_at_the_moment_its_clock_says
        ends = @store.first(:user_sessions, id: "a2")[:expires_at]
        said = [ends - 1, ends].map do |at|
            sweep("--json", clock: Struct.new(:now)
                                         .new(Time.at(0, at, :millisecond)))
            json["lapsed"]
        end
        assert_equal [2, 1], said
    end

    def test_not_printed_it_is_said_to_be_done
        @err = StringIO.new
        closed = Class.new(StringIO) { def flush = raise(Errno::EPIPE) }.new
        assert_equal 1, AppUsers.new(store: @store, out: closed, err: @err)
                                .run(%w[sessions sweep])
        assert_match(/the change is kept, but was not printed/, err)
        assert_equal ["a2"], ids
    end

    # One row at a time on a database: those before a failure are gone.
    def test_stopped_partway_it_says_some_are_gone
        failing = Module.new do
            def delete(...) = @again ? raise(Errno::EIO) : (@again = super)
        end
        assert_equal 1, sweep(store: on_sqlite.extend(failing))
        assert_match(/the change is kept, but what follows it failed/, err)
        assert_equal %w[a2 b1], ids
    end

    # Its constants are looked up in sesam's class before the top level.
    def test_an_application_s_sessions_stay_its_own
        refute Sesam::CLI.const_defined?(:Sessions, false)
    end

    # An application that declared it before sesam had it keeps its own.
    def test_an_application_s_own_takes_its_place
        klass = Class.new(AppUsers) do
            command "sessions sweep", does: "theirs"
            define_method(:sessions_sweep) { |_| report({}) { "theirs" } }
        end
        assert_equal [0, "theirs\n"], [sweep(klass:), out]
        assert_equal 3, ids.size
    end

    private

    def sweep(*, **) = cli("sessions", "sweep", *, **)
    def ids = @store.all(:user_sessions).map { it[:id] }.sort

    # The same rows in a database of the test's, @store from now on.
    def on_sqlite
        tables = %i[users user_sessions].to_h { [it, @store.all(it)] }
        @store = Sesam::SequelStore.new(Sequel.sqlite)
        Sesam.migrate(@store.db)
        tables.each { |name, rows| rows.each { @store.insert(name, it) } }
        @store
    end

    # A session of `name`'s that lapses in `seconds`.
    def kept(name, id, seconds)
        identity = Sesam::Identity.of(@store.first(:users, name:),
                                      how: "password",
                                      at: Time.now - 7200)
        @users.session_kept(identity, id:, expires: Time.now + seconds)
    end
end
