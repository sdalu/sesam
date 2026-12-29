# frozen_string_literal: true

module Sesam
    class JsonStore
        # The stores of this process, each told in a process forked from
        # it (Transactions#forked!), at the fork itself: a child that
        # never calls its store again would hold the lock its parent had
        # taken for as long as it lives.
        module Forks
            # Held weakly: a store nobody uses is no store to tell.
            @stores = ObjectSpace::WeakMap.new

            def self.known(store) = @stores[store] = true

            def self.told = @stores.each_key(&:forked!)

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
end
