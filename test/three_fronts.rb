# frozen_string_literal: true

require "front_contract"
require "sesam/web/rack_middleware"
require "sesam/web/roda_plugin"
require "sesam/web/sinatra_extension"

# One route of an application's (a Proc) served behind each front of
# sesam's (FRONTS): called at any path and verb with the request's Api,
# its env and its Way, the Rack triplet it returns answered.
module ThreeFronts
    include FrontCalls

    # How a route leaves early on its front: `halt` given a Rack
    # triplet, `redirect` given a path, each never returning, as the
    # framework's own (a throw); on Rack, which has neither, a throw to
    # the application's call. `run` given a Rack application, on Roda
    # r.run, else its answer halted with.
    Way = Data.define(:halt, :redirect, :run)

    # Sinatra's application of `route`, bound with `given`.
    def self.sinatra(route, given)
        app = Class.new(Sinatra::Base) do
            register Sesam::Web::SinatraExtension
            ThreeFronts.production(self)
            before do
                halt route.call(sesam, env, ThreeFronts.sinatra_way(self))
            end
        end
        Sesam::Web::SinatraExtension.bind(app, **given)
    end

    # Any host, errors raised, sesam refusing cross-site writes itself.
    def self.production(app)
        app.set :host_authorization, { permitted_hosts: [] }
        app.set :protection, except: :json_csrf
        app.set :show_exceptions, false
        app.set :raise_errors, true
    end

    def self.sinatra_way(app)
        Way.new(halt: ->(answer) { app.halt(answer) },
                redirect: ->(path) { app.redirect(path) },
                run: ->(inner) { app.halt(inner.call(app.env)) })
    end

    # A bare Rack application of `route` behind RackMiddleware.
    def self.rack(route, given)
        app = lambda do |env|
            catch(:left) { route.call(env["sesam.api"], env, rack_way(env)) }
        end
        Sesam::Web::RackMiddleware.new(app, **given)
    end

    def self.rack_way(env)
        Way.new(halt: ->(answer) { throw :left, answer },
                redirect: lambda do |path|
                    throw :left, [302, { "location" => path }, []]
                end,
                run: ->(inner) { throw :left, inner.call(env) })
    end

    # Roda's application of `route`, configured with `given`.
    def self.roda(route, given)
        app = Class.new(Roda)
        app.plugin(Sesam::Web::RodaPlugin, **given)
        app.route do |r|
            way = Way.new(halt: r.method(:halt), redirect: r.method(:redirect),
                          run: r.method(:run))
            r.halt route.call(r.sesam, env, way)
        end
        app.freeze.app
    end

    FRONTS = %i[sinatra rack roda].freeze

    private

    # The block run once a front, its name given, the store afresh and
    # @app the block's route (`route`) behind that front, given
    # #settings and `hooks`.
    def on_fronts(route, hooks: Sesam::Web::Hooks, **more)
        FRONTS.each do |front|
            setup
            given = { settings: settings(**more), hooks: hooks.new }
            @app = ThreeFronts.public_send(front, route, given)
            yield front
        end
    end
end
