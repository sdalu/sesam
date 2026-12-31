# frozen_string_literal: true

module Sesam
    module Web
        # What an Endpoint refuses to be made of, and what a front raises
        # for a request no Endpoint serves: an application sesam cannot
        # serve as it is, said at boot rather than by the request that
        # would find it.
        class BindError < Sesam::Error; end

        # sesam as one application serves it: its Settings, its hooks
        # (Hooks) and its renderer (Replies), each checked here, once,
        # then frozen with it. Its constructor is the whole check: an
        # Endpoint cannot exist unchecked, and every Request is made by
        # one (#request). It holds no framework's object: a front holds
        # it and hands it each request's Rack env (#call), which it
        # answers where it asks one of sesam's routes.
        #
        # Checked: the Settings a Settings; the hooks a Hooks, each hook
        # public, none misspelt (a public method that is no hook), none
        # of Object's methods overridden nor undefined (Plain), each
        # of the application's own (#own?) able to take what sesam
        # calls it with, its notify taking `**`, and those the settings
        # need, and only those, its own (Uses); the renderer a Replies,
        # rendering what sesam renders alone, each renderer able to take
        # its two arguments, none of Object's methods overridden. The
        # hooks and the renderer held are the objects given, frozen. No
        # hook nor renderer is called here.
        class Endpoint
            attr_reader :settings, :hooks, :replies

            def initialize(settings:, hooks: Hooks.new, replies: Replies.new)
                @settings = settings!(settings)
                @hooks = hooks!(hooks)
                @replies = replies!(replies)
                Uses.new(self).check!
                freeze
            end

            # The Request of the request `http` (a ::Rack::Request), the
            # application reaching it through an `api` (Api; OutboxApi
            # for one the outbox runs a hook on: Detached).
            def request(http, api: Api) = Request.new(self, http, api:)

            # sesam's answer to `env` (a Rack env), [status, headers,
            # body], where it asks one of sesam's routes (`route`, its
            # Match: Web.route) there under its settings
            # (Route#there?), nil for any other, which is the
            # application's: the route run by a Request of its own, or
            # by `request` where a front keeps the request's one (its
            # Api then the same through the whole dispatch: RodaPlugin)
            # (Request#run: the gate, then the route set's action), and
            # what it wrote answered whole (Output#answer), a HEAD with
            # no body; a Refused it raises answered as its refusal
            # (Request#refused), what it wrote then dropped. A Request
            # of its own ends with the call, however it ends: nothing it
            # wrote left pending (an exception's, a renderer's), its Api
            # past its dispatch (Output#ended!: one a renderer kept).
            def call(env, route: Web.route(env["REQUEST_METHOD"],
                                           env["PATH_INFO"].to_s),
                     request: nil)
                return unless route&.there?(@settings)
                own = self.request(::Rack::Request.new(env)) unless request
                answer = answered(env, route, request || own)
            ensure
                over!(own, answer) if own
            end

            # `route` run by `request`, its answer whole, or its refusal,
            # kept as made (Output#refusal!) for a front's outermost
            # layer to answer in place of what a middleware between made
            # of it: a Roda class's middleware may pass on a request it
            # admitted, its path rewritten onto one of sesam's routes,
            # which the dispatch then finds (Admitted).
            def answered(env, route, request)
                request.run(route.set, route.action, open: route.open,
                                                     params: route.params)
                request.output.answer(head: env["REQUEST_METHOD"] == "HEAD")
            rescue Refused => e
                refused = request.refused(e)
                request.output.dropped!
                request.output.refusal!(refused)
            end

            # Whether hook `name` is the application's own: its hooks
            # object answers it by a method Hooks does not own.
            def own?(name) = !@hooks.method(name).owner.equal?(Hooks)

            private

            # `request`, one of the Endpoint's own, past its dispatch
            # (#call), its `answer` made or not.
            def over!(request, answer)
                request.output&.stood! if answer
                request.output&.dropped!
                request.output&.ended!
            end

            def settings!(given)
                return given if given.is_a?(Settings)
                raise BindError, "sesam: settings: is a Sesam::Settings, " \
                                 "not a #{given.class}"
            end

            # `given`, a Hooks, checked and frozen. Its class is asked
            # (`in`, Module#===), never `given`, whose is_a? may be
            # undefined: Plain refuses that by name.
            def hooks!(given)
                unless given in Hooks
                    raise BindError, "sesam: hooks: is a Sesam::Web::Hooks, " \
                                     "not a #{given.class}"
                end
                public!(given, Hooks, "hook", "hooks")
                @hooks = given
                calls!
                frozen(given)
            end

            # `given`, a Replies, checked and frozen; its class is asked,
            # as hooks!'s.
            def replies!(given)
                unless given in Replies
                    raise BindError, "sesam: replies: is a " \
                                     "Sesam::Web::Replies, not a #{given.class}"
                end
                public!(given, Replies, "renderer", "replies")
                renders!(given)
                frozen(given)
            end

            # `given` frozen, and itself: never what its freeze returns.
            def frozen(given)
                given.freeze
                given
            end

            # Each renderer of `given` taking the request's Context and
            # what it renders (Web.takes?), never called to find out.
            def renders!(given)
                unable = Replies::NAMES.reject do |name|
                    Web.takes?(given.method(name), 2)
                end
                return if unable.empty?
                raise BindError, "sesam: replies' #{unable.join(", ")} " \
                                 "cannot take the request's Context and " \
                                 "what it renders"
            end

            # Each of `base`'s NAMES public on `given`, and no public
            # method of `given`'s but those and Object's: one undefined
            # or made private would fail the first request calling it,
            # and one more is a name misspelt (send_invite), leaving the
            # default answering.
            def public!(given, base, what, by)
                Plain.check!(given, by)
                hidden!(given, base, what, by)
                stray = given.public_methods - base.public_instance_methods
                return if stray.empty?
                raise BindError, "sesam: #{stray.sort.join(", ")} is no " \
                                 "#{what} of sesam's (#{base}): a helper " \
                                 "of its own is private"
            end

            def hidden!(given, base, what, by)
                hidden = base::NAMES.reject { given.respond_to?(it) }
                return if hidden.empty?
                raise BindError, "sesam: #{by}' #{hidden.sort.join(", ")} " \
                                 "is not public: a #{what} sesam calls"
            end

            # Each hook of the application's own taking the arguments
            # sesam gives it (Web.takes?: as many positional arguments
            # as the default requires, its Context first, and no
            # required keyword), and its notify `**`, what a route told
            # (Api#tell); never called to find out.
            def calls!
                wrong = Hooks::NAMES.select do |name|
                    own?(name) && !takes?(name)
                end
                return if wrong.empty?
                raise BindError, "sesam: #{wrong.sort.join(", ")} cannot " \
                                 "take what sesam calls it with (Web::Hooks)"
            end

            def takes?(name)
                method = @hooks.method(name)
                given = Hooks.instance_method(name).parameters
                             .count { it.first == :req }
                return false unless Web.takes?(method, given)
                name != :notify ||
                    method.parameters.any? { it.first == :keyrest }
            end
        end

        # The hooks an Endpoint's settings need the application's own
        # of, and those they leave with nothing to answer: a hook a
        # setting needs left at its default does nothing, and one no
        # setting asks is never called.
        class Uses
            # The recovery hooks: what links asked for from the sign-in
            # screen call (Settings#recovery).
            RECOVERY = %i[reachable? send_invitation
                          recovery_asked].freeze

            def initialize(endpoint)
                @endpoint = endpoint
                @settings = endpoint.settings
            end

            def check!
                needed!
                idle!
            end

            private

            # Recovery hands no link without reachable? and
            # send_invitation, and a code is sent by send_code alone.
            def needed!
                recovery = %i[reachable? send_invitation]
                want(recovery, "recovery is on") if @settings.recovery
                want(%i[named], "sign_in_named is true") if named?
                want(%i[check_password], "passwords are asked") if asked?
                want(%i[send_code], "a list names code") if code?
                second_needed!
            end

            # The default second_by never asks a code, and asks nothing
            # after a first proof that asks no second
            # (Proof#asks_second?): where no sign_in kind does, `second`
            # is asked of nobody but by the application's own.
            def second_needed!
                second = @settings.second
                if second.include?("code")
                    want(%i[second_by], "second names code, which " \
                                        "the default never asks")
                elsif !second.empty? && !second_asked?
                    want(%i[second_by],
                         "second (#{second.join(", ")}) is asked of nobody " \
                         "by default: no sign_in kind asks a second")
                end
            end

            def second_asked?
                @settings.sign_in.any? { Proofs[it]&.asks_second? }
            end

            def idle!
                unless @settings.recovery
                    idle(RECOVERY, "recovery is off")
                    named? or idle(%i[named], "recovery is off, and " \
                                              "sign_in_named is false")
                end
                idle(%i[check_password], "passwords are kept") unless asked?
                idle(%i[send_code], "no list names code") unless code?
                return unless @settings.second.empty?
                idle(%i[second_by], "second is empty")
            end

            def named? = @settings.sign_in_named?
            def asked? = @settings.passwords_asked?
            def code? = @settings.confirms.include?("code")

            def want(names, why)
                missing = names.reject { @endpoint.own?(it) }
                return if missing.empty?
                raise BindError, "sesam: #{why}: the hooks define " \
                                 "no #{missing.join(", ")}"
            end

            def idle(names, why)
                defined = names.select { @endpoint.own?(it) }
                return if defined.empty?
                raise BindError, "sesam: #{why}: the hooks' " \
                                 "#{defined.join(", ")} would never be called"
            end
        end

        # No public method of Object's (freeze, dup, clone, ==,
        # respond_to?, method..., and what a gem gives every object, as
        # to_json) answered by a given object below Object, nor
        # undefined on it: an Endpoint's checks call them and trust what
        # they say, and one answering otherwise (a freeze that freezes
        # nothing, a respond_to? hiding a hook) would have the Endpoint
        # hold an object other than it checked. They are read off its
        # singleton class, which its own methods cannot answer for.
        module Plain
            # How a given object's singleton class is read without
            # asking it.
            SINGLETON = Kernel.instance_method(:singleton_class)

            # `given` plain, BindError naming `by` (hooks, replies) and
            # the methods else.
            def self.check!(given, by)
                methods = SINGLETON.bind_call(given)
                objects = Object.ancestors
                overridden = defined(methods, by).reject do |name|
                    objects.include?(methods.instance_method(name).owner)
                end
                refuse!(overridden, by,
                        "overrides Object's: sesam holds it as Object answers")
            end

            # Object's public methods `methods` (a singleton class)
            # defines; one undefined (undef_method) is refused here,
            # where instance_method would raise a NameError naming no
            # hook.
            def self.defined(methods, by)
                gone, kept = Object.public_instance_methods.partition do |name|
                    !methods.method_defined?(name) &&
                        !methods.private_method_defined?(name)
                end
                refuse!(gone, by, "is undefined: sesam calls it as Object's")
                kept
            end

            def self.refuse!(names, by, why)
                return if names.empty?
                raise BindError, "sesam: #{by}' #{names.sort.join(", ")} #{why}"
            end
            private_class_method :defined, :refuse!
        end
    end
end
