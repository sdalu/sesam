# frozen_string_literal: true

module Sesam
    module Web
        # The record of a request's one dispatch: a request is
        # dispatched once, through one front. The outermost front makes
        # it in the env as it takes the request in (#of), before any
        # middleware of its own runs, so that every copy of the env
        # passed on from there (env.merge, env.dup) shares it; every
        # front, and every instance dispatch, enters it (#front!,
        # #instance!), and a second entry of either is AnswerError naming
        # what was dispatched again, raised before it runs: a route
        # calling its application again (Sinatra's call(env), a Roda
        # class call), an application behind a sesam of its own mounted
        # in another's, a middleware retrying or calling twice, the same
        # front called twice on one env. Every write a request of it
        # holds is then taken back (#joined), and the error raised again
        # where the outermost dispatch ends (#raised!), so that no answer
        # carries one, a route rescuing the inner error included. A
        # middleware outside the outermost front passing distinct copies
        # of an env no front saw yet passes two requests, each with a
        # record of its own.
        class Dispatched
            # Where the record is kept in a request's env.
            KEY = "sesam.dispatched"

            # The record of `env`, made where none is.
            def self.of(env) = env[KEY] ||= new

            def initialize
                @front = nil
                @instance = nil
                @outputs = []
                @error = nil
            end

            # `what` (a front's application: a class, a RackMiddleware)
            # taking the request in: nothing for the first, AnswerError
            # else (#again!).
            def front!(what)
                again!(what) if @front
                @front = what
                nil
            end

            # Whether `instance` is the one dispatching the request, its
            # dispatch nested in itself (a class registering sesam over a
            # parent that did, a Roda subclass configured again: the
            # dispatch is sesam's twice), which is the one running.
            def nested?(instance) = instance.equal?(@instance)

            # `instance` (an application's instance, Sinatra's or
            # Roda's) dispatching the request: nothing for the first, of
            # the class whose front took it in if one did; AnswerError for
            # any other (#again!).
            def instance!(instance)
                again!(instance.class) if @instance || foreign?(instance)
                @front ||= instance.class
                @instance = instance
                nil
            end

            # `request` (a Request of the request's), its Output taken
            # back whole should the request be dispatched again; itself.
            def joined(request)
                @outputs << request.output
                request
            end

            # Nothing, where the request was dispatched once; the
            # AnswerError of the dispatch again else, raised where the
            # outermost dispatch ends.
            def raised!
                raise @error if @error
            end

            private

            # Whether `instance` is of another class than the one whose
            # front took the request in.
            def foreign?(instance)
                !(@front.nil? || @front.equal?(instance.class))
            end

            # The AnswerError naming `what` dispatched again, kept for
            # #raised!, every write of the request's Outputs taken back
            # (Output#dropped!) and no refusal kept for a front's
            # outermost layer (Output#refusal).
            def again!(what)
                @error = AnswerError.again(what)
                @outputs.each do |output|
                    output.dropped!
                    output.refusal
                end
                raise @error
            end
        end
    end
end
