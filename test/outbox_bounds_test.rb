# frozen_string_literal: true

require "open3"

require "test_helper"

# The outbox drops no security notice for recovery traffic: recovery
# asks (kind :recover) wait in a lane of their own, bounded apart, run
# by workers of their own, so that a burst of them neither fills the
# notices' bound nor holds their workers. An event running past the
# outbox's timeout is ended, said by its class and an id, its slot
# released for the next; and at exit the outbox waits, a few seconds
# at most, for what is queued.
class OutboxBoundsTest < Minitest::Test
    def setup
        @gate = Queue.new
    end

    def test_a_burst_of_recovery_asks_drops_no_notice
        outbox = Sesam::Outbox.new
        _, said = capture_io do
            held(outbox, :recover, Sesam::Outbox::LIMIT + 1)
            assert notified?(outbox), "the notice waited behind recovery"
        end
        refute_match(/notify dropped/, said, "a notice was dropped")
        assert_match(/recover dropped/, said, "recovery asks are unbounded")
    ensure
        released(outbox)
    end

    def test_a_hanging_event_is_ended_and_the_next_runs
        outbox = Sesam::Outbox.new(timeout: 0.1)
        ran = Queue.new
        _, said = capture_io do
            held(outbox, :hang, Sesam::Outbox::WORKERS) { sleep }
            outbox.deliver(event(:next) { ran << true })
            assert ran.pop(timeout: 2), "the next event never ran"
            outbox.drain
        end
        assert_match(/sesam: hang failed: Timeout::Error \(id \h{16}\)/, said)
    end

    def test_the_timeout_is_half_a_minute_unless_given
        assert_equal 30, Sesam::Outbox.new.timeout
    end

    def test_the_timeout_is_a_setting
        store = Sesam::JsonStore.new("/nonexistent")
        given = Sesam::Settings.new(store:, api_keys: true, outbox_timeout: 5)
        assert_equal 5, given.outbox.timeout, "the timeout given is not used"
        assert_raises(Sesam::Settings::Error) do
            Sesam::Settings.new(store:, api_keys: true, outbox_timeout: 0)
        end
    end

    # A bounded drain returns while its event still runs: what is
    # measured is that the drain came back with the event held, not how
    # long it took, so a loaded machine cannot fail it; the long join
    # only stops a drain that never returns from hanging the suite.
    def test_a_drain_given_a_bound_waits_no_longer
        outbox = Sesam::Outbox.new
        ran = false
        outbox.deliver(event(:held) { @gate.pop && ran = true })
        drained = Thread.new { outbox.drain(within: 0.2) }
        refute_nil drained.join(30), "the bounded drain waited on"
        refute ran, "the drain waited for its event"
    ensure
        released(outbox)
    end

    def test_at_exit_what_is_queued_runs
        script = <<~RUBY
            require "sesam"
            box = Sesam::Outbox.new
            work = -> { sleep(0.3) && print("ran") }
            box.deliver(Sesam::Outbox::Event.new(kind: :late, work:))
        RUBY
        out, err, = Open3.capture3(RbConfig.ruby, "-Ilib", "-e", script)
        assert_equal "ran", out, "the process left its event unrun: #{err}"
    end

    private

    # Whether a notice delivered to `outbox` runs within two seconds.
    def notified?(outbox)
        told = Queue.new
        outbox.deliver(event(:notify) { told << true })
        told.pop(timeout: 2)
    end

    # `count` events of `kind` delivered, each waiting for the gate
    # unless given its work.
    def held(outbox, kind, count, &work)
        work ||= -> { @gate.pop }
        count.times { outbox.deliver(event(kind, &work)) }
    end

    def released(outbox)
        (Sesam::Outbox::LIMIT + 1).times { @gate << true }
        outbox&.drain
    end

    def event(kind, &work) = Sesam::Outbox::Event.new(kind:, work:)
end
