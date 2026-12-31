# frozen_string_literal: true

require "rack"

require "sesam"
require "sesam/web/refused"
require "sesam/web/hooks"
require "sesam/web/replies"
require "sesam/web/body"
require "sesam/web/caller_rules"
require "sesam/web/gone"
require "sesam/web/holding"
require "sesam/web/reading"
require "sesam/web/signing"
require "sesam/web/fate"
require "sesam/web/unsent"
require "sesam/web/output"
require "sesam/web/dispatched"
require "sesam/web/context"
require "sesam/web/request"
require "sesam/web/detached"
require "sesam/web/api"
require "sesam/web/endpoint"
require "sesam/web/middleware"
require "sesam/web/part"
require "sesam/web/route_table"
require "sesam/web/change"
require "sesam/web/gate"
require "sesam/web/throttle_keys"
require "sesam/web/limits"
require "sesam/web/carried_proof"
require "sesam/web/ceremony"
require "sesam/web/confirm_asked"
require "sesam/web/confirm_spend"
require "sesam/web/confirm"
require "sesam/web/password_proof"
require "sesam/web/sign_in_name"
require "sesam/web/session_routes"
require "sesam/web/passkey_proof"
require "sesam/web/passkey_sign_in"
require "sesam/web/passkey_routes"
require "sesam/web/pending"
require "sesam/web/second_routes"
require "sesam/web/totp_routes"
require "sesam/web/key_routes"
require "sesam/web/session_list_routes"
require "sesam/web/code_routes"
require "sesam/web/invite_second"
require "sesam/web/invited_passkey"
require "sesam/web/invite_key"
require "sesam/web/invite_routes"
require "sesam/web/recovery_routes"
require "sesam/web/link_routes"

module Sesam
    # The sign-in routes and the gate, shared by every front: what a
    # request of sesam's is (Request, its Output, its Api), the hooks
    # and the renderer an application gives (Hooks, Replies), and the
    # Endpoint that checks them all once, at boot, and makes every
    # Request, and answers sesam's routes (Endpoint#call, the routes
    # of SETS matched by TABLE). It needs Rack alone and knows no
    # framework: a front (Sinatra's: SinatraExtension, `require
    # "sesam/web/sinatra_extension"`) mounts it in front of the
    # application (Middleware) and writes what the application's own
    # routes wrote of their Output to its own response.
    #
    # A refusal is always sesam's own Refused, raised, so that it rolls
    # back the transaction it crosses; the front renders it as the
    # Replies say (Request#refused).
    module Web
        # The route sets, each a Part answering its ROUTES.
        SETS = [SessionRoutes, PasskeyRoutes, SecondRoutes, TotpRoutes,
                KeyRoutes, SessionListRoutes, CodeRoutes, InviteRoutes,
                RecoveryRoutes, LinkRoutes].freeze

        # The route sets' routes, matched by every front (RouteTable).
        TABLE = RouteTable.new(SETS)

        # The route of sesam's `verb` and `path` ask (RouteTable#match:
        # a Match), nil where they ask none.
        def self.route(verb, path) = TABLE.match(verb, path)

        # Whether `verb` and `path` are one of sesam's routes open to all
        # (Route#open): signing in is what a browser with no session
        # does, and one whose session lapsed must still be able to drop
        # it.
        def self.open?(verb, path) = route(verb, path)&.open == true

        # What an answer to a passkey that does not verify is: WebAuthn's
        # error, which exists only where sesam/passkey was loaded.
        def self.unverified
            defined?(::WebAuthn::Error) ? [::WebAuthn::Error] : []
        end

        # Whether `method` (a Method or an UnboundMethod) takes `given`
        # positional arguments and no required keyword, read off its
        # parameters, never called: a hook's or a renderer's (Endpoint),
        # so that one unable to take sesam's call is refused at boot.
        def self.takes?(method, given)
            kinds = method.parameters.map(&:first)
            required = kinds.count(:req)
            !kinds.include?(:keyreq) && required <= given &&
                (kinds.include?(:rest) ||
                 required + kinds.count(:opt) >= given)
        end
    end
end
