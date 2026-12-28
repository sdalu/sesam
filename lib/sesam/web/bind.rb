# frozen_string_literal: true

module Sesam
    module Web
        # What Web.bind refuses, and what a request of an application
        # it did not bind raises (Request.of): an application sesam
        # cannot serve as it is, said at boot rather than by the request
        # that would find it.
        class BindError < Sesam::Error; end

        # The class of the module of hook defaults Web.missing gives an
        # application: a hook a Defaults owns is sesam's, never the
        # application's own (Bind#own?).
        class Defaults < Module; end

        # An application checked before it serves (Web.bind), every
        # helper defined by then: registered, its Settings and renderer
        # sound, no name of sesam's taken (Web.clashes!), no sesam_*
        # method but the hooks and sesam's own (Api's), each hook of its
        # own able to take what sesam calls it with, and those its
        # settings need, and only those, its own (Uses). Bound, the
        # class holds the Settings it was checked with (#mark), which
        # Request.of asks for.
        class Bind
            # The class's instance variable holding the Settings bound:
            # an instance variable of the class alone, so that a
            # subclass, which inherits Sinatra's settings, is not bound
            # by its parent's.
            MARK = :@sesam_bound

            # The names an application's methods may take that are
            # sesam's: the hooks and Api's, public or private (Request
            # adds no helper to the application).
            OWN = (Hooks.instance_methods(false) +
                   Api.instance_methods(false) +
                   Api.private_instance_methods(false)).freeze

            # The Settings `klass`, the class of a request's
            # application, is bound with, where it serves them now;
            # Sesam::Error naming the application else.
            def self.bound!(klass)
                mark = klass.instance_variable_get(MARK)
                return mark if mark.is_a?(Settings) && mark.equal?(klass.sesam)
                raise BindError, "sesam: #{klass} is not bound with its " \
                                 "Settings: config.ru runs " \
                                 "Sesam::Web.bind(#{klass}) after set :sesam"
            end

            # Whether `app`'s hook `name` is its own: found, public or
            # private, in no Defaults (Web.missing) and not in Hooks.
            def self.own?(app, name)
                return false unless app.method_defined?(name) ||
                                    app.private_method_defined?(name)
                owner = app.instance_method(name).owner
                !owner.is_a?(Defaults) && !owner.equal?(Hooks)
            end

            def initialize(app)
                @app = app
            end

            # The application checked and marked; BindError naming the
            # first failure else. The mark is taken away first: an
            # application failing its checks again is bound no longer,
            # not left serving under the mark it held before.
            def bind!
                registered!
                @app.instance_variable_set(MARK, nil)
                settings = settings!
                rewrapped { Replies.declared(@app.sesam_replies) }
                rewrapped { Web.clashes!(@app) }
                hooks!
                Uses.new(@app, settings).check!
                @app.instance_variable_set(MARK, settings)
                @app
            end

            private

            # A class of Sinatra::Base's registering Sesam::Web: an
            # instance (App.new), a module or another Rack application
            # has no settings nor helpers to check.
            def registered!
                unless @app.is_a?(Class) && @app < ::Sinatra::Base
                    raise BindError, "sesam: bind takes a Sinatra::Base " \
                                     "subclass, not #{@app.inspect}"
                end
                return if @app.extensions.include?(Web)
                raise BindError, "sesam: #{@app} does not register Sesam::Web"
            end

            def settings!
                given = @app.sesam
                return given if given.is_a?(Settings)
                raise BindError, "sesam: set :sesam to a Sesam::Settings " \
                                 "(it is a #{given.class})"
            end

            # A Sesam::Error of a check sesam also runs elsewhere, said
            # as a BindError.
            def rewrapped
                yield
            rescue BindError
                raise
            rescue Sesam::Error => e
                raise BindError, e.message
            end

            # The application's hooks: none misspelt (#stray!), each
            # reached (#reachable!) and able to take what it is given
            # (#calls!).
            def hooks!
                stray!
                reachable!
                calls!
            end

            # A sesam_* method that is neither a hook nor sesam's own is
            # a hook misspelt (sesam_send_invite), which would leave the
            # default answering.
            def stray!
                names = @app.instance_methods + @app.private_instance_methods
                stray = names.grep(/\Asesam_/) - OWN
                return if stray.empty?
                raise BindError, "sesam: #{stray.sort.join(", ")} is no hook " \
                                 "of sesam's (Web::Hooks)"
            end

            # Each hook found and answered by the application's own or
            # by sesam's default, never by one hiding the other.
            def reachable!
                present!
                late!
            end

            # A hook method undefined outright (undef_method) leaves
            # sesam a NoMethodError at the first request calling it.
            def present!
                gone = Hooks.instance_methods(false).reject do |name|
                    @app.method_defined?(name) ||
                        @app.private_method_defined?(name)
                end
                return if gone.empty?
                raise BindError, "sesam: #{gone.sort.join(", ")} is not " \
                                 "defined: the application removed it"
            end

            # A hook the default answers though an ancestor after the
            # default's module defines it (a classic application's
            # top-level def, written after Sesam::Web was registered, is
            # a method of Object): the default would win unheard.
            def late!
                late = Hooks.instance_methods(false).select do |name|
                    shadowed?(name)
                end
                return if late.empty?
                raise BindError, "sesam: #{late.sort.join(", ")} was " \
                                 "defined after Sesam::Web was registered, " \
                                 "so that sesam's default answers instead"
            end

            def shadowed?(name)
                owner = @app.instance_method(name).owner
                return false unless owner.is_a?(Defaults)
                after = @app.ancestors.drop_while { !it.equal?(owner) }.drop(1)
                after.any? do |mod|
                    mod.method_defined?(name, false) ||
                        mod.private_method_defined?(name, false)
                end
            end

            # Each hook of the application's own taking the arguments
            # sesam gives it (#takes?), never called to find out.
            def calls!
                wrong = Hooks.instance_methods(false).select do |name|
                    Bind.own?(@app, name) && !takes?(name)
                end
                return if wrong.empty?
                raise BindError, "sesam: #{wrong.sort.join(", ")} cannot " \
                                 "take what sesam calls it with (Web::Hooks)"
            end

            # Whether hook `name` of the application's takes what sesam
            # calls it with: as many positional arguments as the
            # default requires, and no required keyword (sesam_notify's
            # keywords are what the application told, none for sesam's
            # kinds).
            def takes?(name)
                given = Hooks.instance_method(name).parameters
                             .count { it.first == :req }
                Web.takes?(@app.instance_method(name), given)
            end
        end

        # The hooks an application's settings need its own of, and
        # those they leave with nothing to answer (Bind): a hook a
        # setting needs left at its default does nothing, and one no
        # setting asks is never called.
        class Uses
            # The recovery hooks: what links asked for from the sign-in
            # screen call (Settings#recovery).
            RECOVERY = %i[sesam_reachable? sesam_send_invitation
                          sesam_named sesam_recovery_asked].freeze

            def initialize(app, settings)
                @app = app
                @settings = settings
            end

            def check!
                needed!
                idle!
            end

            private

            # Recovery hands no link without sesam_reachable? and
            # sesam_send_invitation, and a code is sent by
            # sesam_send_code alone.
            def needed!
                recovery = %i[sesam_reachable? sesam_send_invitation]
                want(recovery, "recovery is on") if @settings.recovery
                want(%i[sesam_send_code], "a list names code") if code?
                second_needed!
            end

            # The default sesam_second_by never asks a code, and asks
            # nothing after a first proof that asks no second
            # (Proof#asks_second?): where no sign_in kind does, `second`
            # is asked of nobody but by the application's own.
            def second_needed!
                second = @settings.second
                if second.include?("code")
                    want(%i[sesam_second_by], "second names code, which " \
                                              "the default never asks")
                elsif !second.empty? && !second_asked?
                    want(%i[sesam_second_by],
                         "second (#{second.join(", ")}) is asked of nobody " \
                         "by default: no sign_in kind asks a second")
                end
            end

            def second_asked?
                @settings.sign_in.any? { Proofs[it]&.asks_second? }
            end

            def idle!
                idle(RECOVERY, "recovery is off") unless @settings.recovery
                idle(%i[sesam_send_code], "no list names code") unless code?
                return unless @settings.second.empty?
                idle(%i[sesam_second_by], "second is empty")
            end

            def code? = @settings.confirms.include?("code")

            def want(names, why)
                missing = names.reject { Bind.own?(@app, it) }
                return if missing.empty?
                raise BindError, "sesam: #{why}: the application defines " \
                                 "no #{missing.join(", ")}"
            end

            def idle(names, why)
                defined = names.select { Bind.own?(@app, it) }
                return if defined.empty?
                raise BindError, "sesam: #{why}: the application's " \
                                 "#{defined.join(", ")} would never be called"
            end
        end
    end
end
