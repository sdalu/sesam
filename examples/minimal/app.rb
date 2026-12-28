# frozen_string_literal: true

require "sinatra/base"

require "sesam/web/sinatra_extension"

# An application behind sesam: every request of its own gated before
# it runs (a cross-site write refused, then who is calling), sesam's
# sign-in routes beside it (POST /session/password, DELETE /session,
# GET /session), and one route of its own for a user alone.
class MinimalApp < Sinatra::Base
    register Sesam::Web::SinatraExtension
    # sesam refuses cross-site writes; JsonCsrf would hide its 403.
    set :protection, except: :json_csrf

    # A user by a credential of their own: a session here.
    get("/secret") { sesam.answer({ user: sesam.user! }) }
end
