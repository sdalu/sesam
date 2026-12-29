# frozen_string_literal: true

# examples/minimal with no framework: alice, added at boot with a
# password, signs in by POST /session/password {name, password},
# reaches GET /secret, which api.user! keeps for a user, and signs out
# by DELETE /session. Run it from a bundle holding sesam, sinatra (for
# rack-protection), sequel, sqlite3, rackup and a server:
# `SESAM_EXAMPLE=1 bundle exec rackup examples/rack/config.ru`
# (SESAM_STORE=json for a JsonStore, an SQLite in memory else, both
# emptied at each boot); SESAM_EXAMPLE=1 lets it start on the fallbacks
# examples/support.rb gives, which anyone can read. For a real
# deployment: leave SESAM_EXAMPLE unset; set SESSION_SECRET (32 random
# bytes or more, kept across restarts) and SESAM_DATABASE_URL or
# SESAM_STORE_PATH, for the store kept across restarts; serve it over
# https; and set APP_URL, whose host is the one it answers, and PROXIES,
# the addresses of the proxies its clients come through, empty for none
# (examples/minimal says why).
#
# The SQLite in memory serves one process: for a server that forks
# workers (WEB_CONCURRENCY, puma's -w), set SESAM_DATABASE_URL to a
# file (sqlite://PATH), SESAM_EXAMPLE=1 kept.

# alice is added at a boot only where the store holds no alice, so
# that a kept store keeps her own password and keys across restarts;
# a deployment gives users their passwords through invitations, not
# ALICE_PASSWORD.

require "uri"

require "rack/protection"

require_relative "../support"
require_relative "app"

store = SesamExample.store
SesamExample.alice(store) # a kept store keeps her as she is
SesamExample.let_go(store) # before the server forks

settings = Sesam::Settings.new(
    store:, sign_in: %w[password],
    proxies: SesamExample.proxies, # those clients come through
    invitation: { sessions: :end }, # an administrator's (Users#invite)
    session: Sesam::Session.new(SesamExample.secret("SESSION_SECRET"),
                                lifetime: 7 * 86_400),
    fresh_for: 600 # how recent a sign-in confirms (seconds)
)

# The one host served, APP_URL's: a request naming another (Host,
# X-Forwarded-Host or Forwarded) is refused (403) outside sesam, before
# any route of sesam's or the application's runs
# (examples/lan-and-keys/app.rb says why).
use Rack::Protection::HostAuthorization,
    permitted_hosts: [URI(SesamExample.url("APP_URL")).host]

# sesam's routes, and every other request admitted before the
# application: its Endpoint made, and checked, as the stack is built.
# In parentheses: `settings:` ending a line unparenthesized would take
# the next line as its value.
use(Sesam::Web::RackMiddleware, settings:)

# The application's HEAD answered with no body: a bare Rack application
# answers a HEAD as its GET, body and all, and Rack takes that body
# off only where asked (sesam's own answers carry none).
use Rack::Head

run RackExampleApp.new
