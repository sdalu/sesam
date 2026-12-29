# frozen_string_literal: true

# Passwords alone: alice, added at boot with a password, signs in by
# POST /session/password {name, password}, reaches GET /secret, which
# sesam.user! keeps for a user, and signs out by DELETE /session. Run
# it from a bundle holding sesam, sinatra, sequel, sqlite3, rackup and
# a server: `SESAM_EXAMPLE=1 bundle exec rackup
# examples/minimal/config.ru` (SESAM_STORE=json for a JsonStore, an
# SQLite in memory else, both emptied at each boot);
# SESAM_EXAMPLE=1 lets it start on the fallbacks examples/support.rb
# gives, which anyone can read. For a real deployment: leave
# SESAM_EXAMPLE unset; set SESSION_SECRET (32 random bytes or more,
# kept across restarts) and SESAM_DATABASE_URL or SESAM_STORE_PATH,
# for the store kept across restarts; serve it over https; set APP_URL,
# whose host is the one it answers (host_authorization); and set PROXIES
# to the addresses of the proxies its clients come through, the one
# ending https among them, or empty where they connect to it directly:
# a proxy left out counts every client as itself, one stranger's wrong
# passwords refusing them all, and one listed writes Forwarded
# (docs/proxies.md).
#
# The SQLite in memory serves one process: for a server that forks
# workers (WEB_CONCURRENCY, puma's -w), set SESAM_DATABASE_URL to a
# file (sqlite://PATH), SESAM_EXAMPLE=1 kept.

# alice is added at a boot only where the store holds no alice, so
# that a kept store keeps her own password and keys across restarts;
# a deployment gives users their passwords through invitations, not
# ALICE_PASSWORD.

require "uri"

require_relative "../support"
require_relative "app"

store = SesamExample.store
SesamExample.alice(store) # a kept store keeps her as she is
SesamExample.let_go(store) # before the server forks

# The one host served, APP_URL's: Sinatra refuses (403) a request
# naming another (Host, X-Forwarded-Host or Forwarded) before any route
# runs (examples/lan-and-keys/app.rb says why).
hosts = [URI(SesamExample.url("APP_URL")).host]
MinimalApp.set :host_authorization, { permitted_hosts: hosts }

settings = Sesam::Settings.new(
    store:, sign_in: %w[password],
    proxies: SesamExample.proxies, # those clients come through
    invitation: { sessions: :end }, # an administrator's (Users#invite)
    session: Sesam::Session.new(SesamExample.secret("SESSION_SECRET"),
                                lifetime: 7 * 86_400),
    fresh_for: 600 # how recent a sign-in confirms (seconds)
)

run Sesam::Web::SinatraExtension.bind(MinimalApp, settings:)
