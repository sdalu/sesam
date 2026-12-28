# frozen_string_literal: true

require "sinatra/base"

require "sesam/web/sinatra_extension"

# An application behind sesam: its own routes gated, sesam's sign-in
# routes beside them (POST /session/password, DELETE /session, GET
# /session), and one route of its own for a user alone.
class MinimalApp < Sinatra::Base
    register Sesam::Web::SinatraExtension
    # sesam refuses cross-site writes; JsonCsrf would hide its 403.
    set :protection, except: :json_csrf

    # Cross-site writes refused, then who is calling, but on the routes
    # open to all (signing in and out).
    before do
        sesam.same_origin!
        sesam.admit! unless sesam.open?
    end

    # A user by a credential of their own: a session here.
    get("/secret") { sesam.answer({ user: sesam.user! }) }
end
