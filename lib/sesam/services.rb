# frozen_string_literal: true

require "sesam/outbox"

module Sesam
    # What runs while an application serves, held apart from its
    # configuration (Settings), which is frozen: the counters, which
    # change at every failure counted (`throttle`, `recovery_daily`:
    # Throttle unless the application gave its own), and the outbox,
    # which runs what follows an answer off the request's thread
    # (Outbox), each event ended past `outbox_timeout` seconds. One
    # for each Settings, so one an application.
    class Services
        attr_reader :throttle, :recovery_daily, :outbox

        def initialize(throttle:, recovery_daily:, outbox_timeout:)
            @throttle = throttle
            @recovery_daily = recovery_daily
            @outbox = Outbox.new(timeout: outbox_timeout)
            freeze
        end
    end
end
