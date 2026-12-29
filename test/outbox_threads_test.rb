# frozen_string_literal: true

require "web_support"

# A thread the system refuses (Thread.new raising at the process's
# limit) holds no event back and fails no request: with one worker
# alive the event is run, and with none it is said failed, as any
# failure there, its slot free.
class OutboxThreadsTest < Minitest::Test
    include WebSupport

    REFUSED = "can't create Thread: Resource temporarily unavailable"
    SAID = /\Asesam: notify failed: ThreadError \(id \h{16}\)\n\z/

    # More than any drain here takes, so that one never returning fails
    # the test rather than hang the suite.
    WITHIN = 30

    def test_an_event_runs_with_one_worker_refused
        outbox = Sesam::Outbox.new
        ran = Queue.new
        _, said = capture_io { refusing(1) { noted(outbox, ran) } }
        assert ran.pop(timeout: WITHIN), "the event never ran"
        assert_drained outbox
        assert_empty said
    end

    def test_an_event_with_no_worker_is_said_failed
        outbox = Sesam::Outbox.new
        ran = Queue.new
        _, said = capture_io { refusing { noted(outbox, ran) } }
        assert_match SAID, said
        assert_drained outbox
        noted(outbox, ran)
        assert_equal :ran, ran.pop(timeout: WITHIN), "the next never ran"
        assert_empty ran, "the event said failed ran"
    end

    def test_no_slot_is_held_by_events_no_worker_took
        outbox = Sesam::Outbox.new
        _, said = capture_io do
            refusing { (Sesam::Outbox::LIMIT + 1).times { noted(outbox, []) } }
        end
        refute_match(/outbox full/, said)
    end

    def test_a_change_kept_is_answered_as_made
        signed_in_as_alice
        changed = "a new password, long enough"
        given = { current: PASSWORD, password: changed }
        _, said = capture_io do
            refusing { call(:put, "/session/password", given) }
        end
        assert_equal 200, last_response.status
        assert users.password_match?("alice", changed)
        assert_match SAID, said
    end

    # An ask answered as any other, nothing made nor counted by name:
    # the next one mails its link.
    def test_a_recovery_ask_no_worker_took_leaves_nothing
        @given = { recovery: {}, limits: { recover_by_try: 1 } }
        @profiles["alice"] = { email: "alice@example.org" }
        capture_io { refusing { assert_equal 202, asked } }
        assert_equal 0, @store.count(:invites)
        assert_equal 202, asked
        assert_equal(1, @told.count { it.first == :invited })
    end

    private

    # The block run with Thread.new refused `times` times, each time
    # where not given.
    def refusing(times = nil, &)
        made = Thread.method(:new)
        refused = lambda do |*given, &block|
            raise ThreadError, REFUSED if times.nil? || (times -= 1) >= 0
            made.call(*given, &block)
        end
        Thread.stub(:new, refused, &)
    end

    # An event delivered that notes it `ran`.
    def noted(outbox, ran)
        outbox.deliver(Sesam::Outbox::Event.new(kind: :notify,
                                                work: -> { ran << :ran }))
    end

    def assert_drained(outbox)
        drained = Thread.new { outbox.drain }
        refute_nil drained.join(WITHIN), "the drain never returned"
    ensure
        drained.kill
    end

    def asked = call(:post, "/session/recover", { who: "alice" })
end
