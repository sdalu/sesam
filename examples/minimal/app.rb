# frozen_string_literal: true

require "sinatra/base"

require "sesam/web"

# An application behind sesam: its own routes gated, sesam's sign-in
# routes beside them (POST /session/password, DELETE /session, GET
# /session), and one route of its own for a user alone.
class MinimalApp < Sinatra::Base
    register Sesam::Web

    # Cross-site writes refused, then who is calling, but on the routes
    # open to all (signing in and out).
    before do
        sesam_same_origin!
        sesam_admit! unless sesam_open?
    end

    # A user by a credential of their own: a session here.
    get("/secret") { sesam_answer({ user: sesam_user! }) }
end
