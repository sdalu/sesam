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

    # By the command's clock, as every other command.
    def test_at_the_moment_its_clock_says
        later = Struct.new(:now).new(Time.now + 7200)
        assert_equal 0, sweep(clock: later)
        assert_equal "3 lapsed sessions removed\n", out
    end

    def test_not_printed_it_is_said_to_be_done
        @err = StringIO.new
        closed = Class.new(StringIO) { def flush = raise(Errno::EPIPE) }.new
        assert_equal 1, AppUsers.new(store: @store, out: closed, err: @err)
                                .run(%w[sessions sweep])
        assert_match(/the change is kept, but was not printed/, err)
        assert_equal ["a2"], ids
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

    # A session of `name`'s that lapses in `seconds`.
    def kept(name, id, seconds)
        identity = Sesam::Identity.of(@store.first(:users, name:),
                                      how: "password",
                                      at: Time.now - 7200)
        @users.session_kept(identity, id:, expires: Time.now + seconds)
    end
end
