# frozen_string_literal: true

module Sesam
    # What this process holds a lock by (a JsonStore, a SharedThrottle's
    # journal), each told in a process forked from it (#forked!), at the
    # fork itself: a child that never calls it again would hold the lock
    # its parent had taken for as long as it lives.
    module Forks
        # Held weakly: one nobody uses is none to tell.
        @known = ObjectSpace::WeakMap.new

        def self.known(holder) = @known[holder] = true

        def self.told = @known.each_key(&:forked!)

        # What Kernel#fork, Process.fork and IO.popen("-") call; and
        # Process.daemon, which forks without it and returns in the
        # child alone.
        module Hook
            def _fork = super.tap { Forks.told if it.zero? }
            def daemon(...) = super.tap { Forks.told }
        end

        Process.singleton_class.prepend(Hook)
    end
end
