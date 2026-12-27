# frozen_string_literal: true

require "sinatra/base"

require "sesam/web"

# An application on a household's LAN, behind a proxy: a browser on
# the LAN is let in as the LAN, a script anywhere with its API key, a
# user anywhere with their password.
class LanAndKeysApp < Sinatra::Base
    register Sesam::Web

    # The hosts this application answers under, and no other: Sinatra
    # refuses (403) a request naming another in Host, X-Forwarded-Host
    # or Forwarded, before any route or filter runs. Outside
    # development Sinatra permits every host unless told, and
    # sesam_same_origin! takes the request's Host for the
    # application's own: without this list a page served under a name
    # that resolves here (DNS rebinding) would pass for it. Put the
    # deployment's own hosts in place of app.example.org.
    set :host_authorization, { permitted_hosts: ["app.example.org"] }

    # What the application tells GET /session of each user, besides
    # sesam's own keys: config.ru sets it.
    set :profiles, {}

    before do
        sesam_same_origin!
        sesam_admit! unless sesam_open?
    end

    # Anyone admitted, the LAN among them: sesam_who names them for an
    # audit line, lan:ADDR for the LAN.
    get("/status") { sesam_answer({ who: sesam_who }) }

    # A user by a credential of their own, a key or a session; the LAN
    # is no user (403 user_required).
    get("/me") { sesam_answer({ user: sesam_user! }) }

    helpers do
        def sesam_profile(name) = settings.profiles.fetch(name, {})
    end
end
