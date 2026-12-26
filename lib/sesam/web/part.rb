# frozen_string_literal: true

module Sesam
    module Web
        # A route of a Part's (its ROUTES): the verb and path, and the
        # method of the Part that answers it.
        Route = Data.define(:verb, :path, :action)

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

            # A helper of sesam's routes not yet a Part's.
            def helper(name, ...) = @request.helper(name, ...)
        end
    end
end
