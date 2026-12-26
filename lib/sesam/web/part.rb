# frozen_string_literal: true

module Sesam
    module Web
        # A route of a Part's (its ROUTES): the verb and path, the
        # method of the Part that answers it, and whether it is open to
        # all (reached unadmitted: Request#run).
        Route = Data.define(:verb, :path, :action, :open) do
            def initialize(verb:, path:, action:, open: false) = super

            # A route reached unadmitted.
            def self.open_to_all(verb, path, action)
                new(verb, path, action, true)
            end
        end

        # What a route set and the request's collaborators (Limits,
        # Ceremony, Confirm) are made of: a plain object taking the
        # request's Request, never a helper of the application's, so
        # that no name of sesam's is added to it. It reaches the
        # application through that Request alone: the answer, its
        # status and headers, the response, the params, and the hooks
        # (Hooks), the application's own where it defines one.
        class Part
            def initialize(request)
                @request = request
            end

            Hooks.instance_methods(false).each do |name|
                define_method(name) { |*args| @request.hook(name, *args) }
            end
            private(*Hooks.instance_methods(false))

            private

            def sesam_request = @request

            def sesam = @request.settings

            def part(kind) = @request.part(kind)

            def limits = @request.part(Limits)

            def ceremony = @request.part(Ceremony)

            def confirm = @request.part(Confirm)

            def answer(data) = @request.answer(data)

            def status(code) = @request.status(code)

            def headers(...) = @request.headers(...)

            def response = @request.response

            def params = @request.params

            # `value` spent once (Spent), kept spent for `seconds`: the
            # longest what it is may last. false where it was already.
            # In `store` where the caller holds one open (a store that
            # is a lock is taken once), so that the spend is kept with
            # what it guards.
            def spend_once!(value, seconds, store = nil)
                expires = Time.now + seconds
                return sesam.spent_in(store).spend!(value, expires:) if store
                sesam.store { sesam.spent_in(it).spend!(value, expires:) }
            end

            # The block given `store` where the caller holds one open,
            # else the store opened for it.
            def in_store(store, &) = store ? yield(store) : sesam.store(&)

            # The token service (Tokens), nil where no session is given.
            def tokens = sesam.session&.tokens
        end
    end
end
