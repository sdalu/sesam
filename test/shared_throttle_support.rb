# frozen_string_literal: true

require "fork_support"

# Throttles on one file, each as another process would hold it, and
# processes forked to count on it.
module SharedThrottleSupport
    include ForkSupport

    Shared = Sesam::SharedThrottle

    def setup
        super
        @counts = "#{@path}.counts"
    end

    def shared(window: 900) = Shared.new(@counts, window:)

    def written = File.binread(@counts)
    def lines = written.lines.size - 1
end
