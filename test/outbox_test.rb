# frozen_string_literal: true

require "web_support"

# What follows a kept change runs off the request (Web::Outbox,
# Settings#outbox): sesam_notify told by a worker once the change is
# kept, a failure there said on the server's output by its class and an
# id, never its message, and never a 500 for a change that was kept.
# The queue is bounded: past it, an event is dropped, said by its kind.
class OutboxTest < Minitest::Test
    include WebSupport

    NEW = "a new password, long enough"

    def test_a_notice_failing_leaves_the_change_answered_and_kept
        signed_in_as_alice
        app.define_method(:sesam_notify) { |*| raise IOError, "to a@b.org" }
        _, said = capture_io { changed }
        assert_equal 200, last_response.status,
                     "a kept change is answered as failed"
        assert users.password_match?("alice", NEW), "the change was lost"
        assert_match(/sesam: notify failed: IOError \(id \h{16}\)/, said)
        refute_includes said, "a@b.org", "the failure's message is said"
    end

    def test_a_notice_is_told_off_the_request_s_thread
        signed_in_as_alice
        threads = []
        app.define_method(:sesam_notify) { |*| threads << Thread.current }
        changed
        refute_empty threads, "no notice was told"
        refute_equal Thread.current, threads.first,
                     "the notice was told on the request's thread"
    end

    def test_past_the_bound_an_event_is_dropped_said_by_its_kind
        outbox = Sesam::Web::Outbox.new
        gate = Queue.new
        _, said = capture_io do
            (Sesam::Web::Outbox::LIMIT + 1).times do
                outbox.deliver(event(:held) { gate.pop })
            end
        end
        assert_match(/sesam: outbox full, held dropped/, said)
        Sesam::Web::Outbox::LIMIT.times { gate << true }
        outbox.drain
    end

    def test_drain_waits_for_every_event
        outbox = Sesam::Web::Outbox.new
        done = Queue.new
        5.times { outbox.deliver(event(:slow) { sleep(0.01) && (done << 1) }) }
        outbox.drain
        assert_equal 5, done.size, "drain returned before the events ran"
    end

    def test_a_setting_s_outbox_is_one
        assert_kind_of Sesam::Web::Outbox, settings.outbox
    end

    private

    # alice's password changed.
    def changed
        call(:put, "/session/password", { current: PASSWORD, password: NEW })
    end

    def event(kind, &work) = Sesam::Web::Outbox::Event.new(kind:, work:)
end
