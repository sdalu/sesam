# frozen_string_literal: true

module Sesam
    class CLI
        # The sessions kept in the store (Users::Sessions).
        module Sessions
            private

            # Those lapsed gone, anyone's. In no #change, a transaction
            # that Users#sessions_lapsed! refuses to run in: nothing is
            # told, no one being let in or kept out by it.
            def sessions_sweep(call)
                lapsed = users(call.store).sessions_lapsed!(now: @clock.now)
                noted(nil, lapsed, true) if lapsed.positive?
                report({ lapsed: }) do
                    "#{lapsed} lapsed session#{"s" unless lapsed == 1} removed"
                end
            end
        end
    end
end
