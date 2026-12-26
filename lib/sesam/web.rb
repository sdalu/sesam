# frozen_string_literal: true

begin
    require "sinatra/base"
rescue LoadError
    raise LoadError, "sesam/web needs the sinatra gem: add it to the " \
                     "application's Gemfile"
end

require "sesam"
require "sesam/web/replies"
require "sesam/web/request"
require "sesam/web/api"
require "sesam/web/part"
require "sesam/web/limits"
require "sesam/web/ceremony"
require "sesam/web/confirm"
require "sesam/web/session_routes"
require "sesam/web/passkey_proof"
require "sesam/web/passkey_routes"
require "sesam/web/second_routes"
require "sesam/web/totp_routes"
require "sesam/web/code_routes"
require "sesam/web/invite_routes"
require "sesam/web/recovery_routes"
require "sesam/web/tokens"

module Sesam
    # The sign-in routes and the gate's helpers, as a Sinatra extension:
    # `register Sesam::Web` in the application, `set :sesam,` its
    # Settings, and `same_origin!` then `admit! unless sesam_open?` in a
    # before filter.
    #
    # What the application may define, else sesam's default is used
    # (Replies, Hooks): `answer`, `refuse` (handed a Message, raising: a
    # refusal must roll back the transaction it crosses), `refusal` (what
    # a Refused answers), `parsed_body`, and the hooks
    # `sesam_changed(name, store)` (in the transaction where a user changed
    # their way in), `sesam_notify(name, kind)` (after it, :password or
    # :passkey set, :passkey_removed, :totp, :totp_removed; :link for a
    # one-shot link spent) and
    # `sesam_profile(name)` (a Hash merged into what
    # GET /session and an invitation's check answer). A method the
    # application already has is never replaced, whichever comes first.
    # What it calls of sesam is Api's, which it may not define itself
    # (#clashes!): sesam's routes call the request's Request directly.
    module Web
        # What a caller reaches without being admitted: signing in is
        # what a browser with no session does, and one whose session
        # lapsed must still be able to drop it.
        OPEN = [%w[POST /session/challenge], %w[POST /session],
                %w[POST /session/password], %w[POST /session/invite/check],
                %w[POST /session/invite], %w[POST /session/invite/challenge],
                %w[POST /session/invite/passkey], %w[POST /session/recover],
                %w[POST /session/link], %w[POST /session/second/challenge],
                %w[POST /session/second], %w[POST /session/second/code],
                %w[DELETE /session]].freeze

        # The route sets, each a Part answering its ROUTES.
        SETS = [SessionRoutes, PasskeyRoutes, SecondRoutes, TotpRoutes,
                CodeRoutes, InviteRoutes, RecoveryRoutes].freeze

        def self.registered(app)
            app.set :sesam, nil unless app.respond_to?(:sesam)
            app.helpers(missing(app, Replies), missing(app, Hooks))
            clashes!(app)
            app.helpers Api
            app.error(Refused) { refusal(env["sinatra.error"]) }
            SETS.each { draw(app, it) }
            app.set(RecoveryRoutes::DAILY, Throttle.new(window: 86_400))
            app.register Tokens
        end

        # The routes of `set` (a Part's ROUTES) on `app`, each answered
        # by the request's `set` (Request#run).
        def self.draw(app, set)
            set::ROUTES.each do |route|
                app.public_send(route.verb, route.path) do
                    Request.of(self).run(set, route.action)
                end
            end
        end

        # What an answer to a passkey that does not verify is: WebAuthn's
        # error, which exists only where sesam/passkey was loaded.
        def self.unverified
            defined?(::WebAuthn::Error) ? [::WebAuthn::Error] : []
        end

        # Api's names are sesam's: an application defining one already
        # would mean two things by it in its own routes.
        def self.clashes!(app)
            taken = Api.public_instance_methods(false).select do |name|
                (app.method_defined?(name) ||
                 app.private_method_defined?(name)) &&
                    app.instance_method(name).owner != Api
            end
            return if taken.empty?
            raise Sesam::Error, "sesam: the application already defines " \
                                "#{taken.join(", ")}, sesam's own (Web::Api)"
        end

        # `defaults`' methods the app does not have yet, as a module.
        def self.missing(app, defaults)
            methods = defaults.instance_methods(false).reject do |name|
                app.method_defined?(name) || app.private_method_defined?(name)
            end
            Module.new do
                methods.each { define_method(it, defaults.instance_method(it)) }
            end
        end
    end
end
