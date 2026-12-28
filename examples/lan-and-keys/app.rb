# frozen_string_literal: true

require "sinatra/base"

require "sesam/web/sinatra_extension"

# An application on a household's LAN, behind a proxy: a browser on
# the LAN is let in as the LAN, a script anywhere with its API key, a
# user anywhere with their password.
class LanAndKeysApp < Sinatra::Base
    register Sesam::Web::SinatraExtension
    # sesam refuses cross-site writes; JsonCsrf would hide its 403.
    set :protection, except: :json_csrf

    # The hosts this application answers under, and no other: Sinatra
    # refuses (403) a request naming another in Host, X-Forwarded-Host
    # or Forwarded, before any route or filter runs. Outside
    # development Sinatra permits every host unless told, and
    # sesam.same_origin! takes the request's Host for the
    # application's own: without this list a page served under a name
    # that resolves here (DNS rebinding) would pass for it. Put the
    # deployment's own hosts in place of app.example.org.
    set :host_authorization, { permitted_hosts: ["app.example.org"] }

    before do
        sesam.same_origin!
        sesam.admit! unless sesam.open?
    end

    # Anyone admitted, the LAN among them: sesam.who names them for an
    # audit line, lan:ADDR for the LAN.
    get("/status") { sesam.answer({ who: sesam.who }) }

    # A user by a credential of their own, a key or a session; the LAN
    # is no user (403 user_required).
    get("/me") { sesam.answer({ user: sesam.user! }) }
end
