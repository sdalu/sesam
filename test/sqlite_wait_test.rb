# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Two threads of one process writing to one SQLite file at once: the one
# waiting lets the other go on to its commit (Sesam::SqliteWait), however
# the application's database was given, and both writes are kept.
class SqliteWaitTest < Minitest::Test
    def setup
        @dir = Dir.mktmpdir
        @db = Sequel.sqlite(File.join(@dir, "app.db"), timeout: 4000)
    end

    def teardown
        @db.disconnect
        FileUtils.remove_entry(@dir)
    end

    def test_a_writer_waiting_lets_the_one_waited_for_go_on
        took, kept = both(users)
        assert_equal %w[alice bruno], kept
        assert_operator took, :<, 3, "the process stood still"
    end

    # The connections open before the store is made, and those of a
    # database frozen after the migration.
    def test_on_a_database_frozen_and_open_already
        Sesam.migrate(@db)
        took, = both(Sesam::Users.new(Sesam::SequelStore.new(@db.freeze)))
        assert_operator took, :<, 3, "the process stood still"
    end

    # A connection another thread holds as the store is made is passed
    # over, and reached by the next made.
    def test_a_connection_held_meanwhile_is_reached_by_the_next
        set = []
        holding do |connection|
            connection.define_singleton_method(:busy_handler_timeout=) do |ms|
                set << ms
            end
            Sesam::SequelStore.new(@db)
            assert_empty set
        end
        2.times { Sesam::SequelStore.new(@db) }
        assert_equal [4000], set
    end

    # A connection of another server's, open, hides none held.
    def test_nor_is_one_held_hidden_by_another_server_s
        @db = Sequel.sqlite(File.join(@dir, "app.db"), servers: { ro: {} })
        @db.synchronize(:ro) { nil }
        holding do
            Sesam::SequelStore.new(@db)
            refute @db.sesam_waits
        end
        Sesam::SequelStore.new(@db)
        assert @db.sesam_waits
    end

    # The application's own write waiting for one of sesam's.
    def test_the_application_s_own_write_waits_alike
        made = users
        @db.create_table(:notes) { String :text }
        holding = Queue.new
        writer = Thread.new { holding.pop && @db[:notes].insert(text: "a") }
        took = timed do
            hold_open(made, "alice", holding)
            writer.join
        end
        assert_equal 1, @db[:notes].count
        assert_operator took, :<, 3, "the process stood still"
    end

    # An event's timeout reaching a thread that waits: the connection
    # serves the next.
    def test_an_interrupt_while_waiting_leaves_the_connection_good
        made = users
        holding = Queue.new
        holder = Thread.new { hold_open(made, "alice", holding, 0.5) }
        holding.pop
        assert_raises(Timeout::Error) do
            Timeout.timeout(0.1) { made.add("bruno") }
        end
        holder.join
        assert_equal "carol", made.add("carol") && made.named("carol")
    end

    def test_an_sqlite3_whose_wait_an_interrupt_breaks_is_refused
        error = assert_raises(Sesam::Error) do
            Sesam::SqliteWait.least!("2.10.1")
        end
        assert_match(/sqlite3 2\.10\.2 or later, not 2\.10\.1/, error.message)
        assert_nil Sesam::SqliteWait.least!("2.10.2")
    end

    private

    # The block given a connection another thread holds meanwhile.
    def holding
        held, go = Array.new(2) { Queue.new }
        holder = Thread.new do
            @db.synchronize { |connection| (held << connection) && go.pop }
        end
        yield held.pop
        go << true
        holder.join
    end

    def users
        Sesam.migrate(@db)
        Sesam::Users.new(Sesam::SequelStore.new(@db))
    end

    # alice added by a transaction held open a while, bruno by another
    # thread meanwhile: how long both took, and who is kept.
    def both(made)
        holding = Queue.new
        other = Thread.new { holding.pop && made.add("bruno") }
        took = timed do
            hold_open(made, "alice", holding)
            other.join
        end
        [took, made.names.sort]
    end

    # `name` added, its transaction left open `seconds` once `holding`
    # is told: long enough for another thread to come and wait.
    def hold_open(made, name, holding, seconds = 0.1)
        made.instance_variable_get(:@store).transaction do
            made.add(name)
            holding << true
            sleep seconds
        end
    end

    def timed
        from = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        yield
        Process.clock_gettime(Process::CLOCK_MONOTONIC) - from
    end
end
