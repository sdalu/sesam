# frozen_string_literal: true

module Sesam
    class CLI
        # The sessions kept in the store (Users::Sessions) swept.
        module Sweeping
            private

            # Those lapsed gone, anyone's. In no #change, a transaction
            # that Users#sessions_lapsed! refuses to run in: nothing is
            # told, no one being let in or kept out by it. On a mistyped
            # path, a daily job would find nothing to do for ever.
            def sessions_sweep(call)
                document!(call.store)
                lapsed = users(call.store).sessions_lapsed!(now: @clock.now) do
                    noted(nil, true, true)
                end
                report({ lapsed: }) do
                    "#{lapsed} lapsed session#{"s" unless lapsed == 1} removed"
                end
            end
        end
    end
end
