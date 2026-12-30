# frozen_string_literal: true

module Sesam
    class CLI
        # A user locked and unlocked (Users::Locking).
        module Locking
            private

            def lock(call)
                now = @clock.now
                turned(call, true) { users(call.store).lock!(it, now:) }
            end

            def unlock(call)
                turned(call, false) { users(call.store).unlock!(it) }
            end

            # The lock turned by the block, which answers whether it was;
            # nothing told where it was so already.
            def turned(call, locked)
                done = change(call) { yield(it) || Telling::NOTHING }
                report({ user: call.name, locked: }) do
                    next "#{call.name} #{turned_text(locked)}" if done == true
                    so = locked ? "locked already" : "not locked"
                    "#{call.name} is #{so}"
                end
            end

            def turned_text(locked)
                return "locked, their sessions and links ended" if locked
                "unlocked, let in by what is theirs: sign in again"
            end
        end
    end
end
