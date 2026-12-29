# frozen_string_literal: true

# examples/minimal on Roda: alice, added at boot with a password, signs
# in by POST /session/password {name, password}, reaches GET /secret,
# which r.sesam.user! keeps for a user, and signs out by DELETE
# /session. Run it from a bundle holding sesam, roda, rack-protection,
# sequel, sqlite3, rackup and a server: `SESAM_EXAMPLE=1 bundle exec
# rackup examples/roda/config.ru` (SESAM_STORE=json for a JsonStore,
# an SQLite in memory else, both emptied at each boot); SESAM_EXAMPLE=1
# lets it start on the fallbacks examples/support.rb gives, which
# anyone can read. For a real deployment: as examples/minimal says.
#
# The SQLite in memory serves one process: for a server that forks
# workers (WEB_CONCURRENCY, puma's -w), set SESAM_DATABASE_URL to a
# file (sqlite://PATH), SESAM_EXAMPLE=1 kept.

require "rack/protection"
require "uri"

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

# sesam's plugin is loaded before the class is frozen, which takes no
# plugin after, on a class of its own for these Settings: Roda
# subclasses no frozen class, and a class configured is the one
# served (a subclass is configured anew).
app = Class.new(RodaExampleApp)
app.plugin(Sesam::Web::RodaPlugin, settings:)

# The one host served, APP_URL's: a request naming another (Host,
# X-Forwarded-Host or Forwarded) is refused (403) before sesam's routes
# or the tree run (examples/lan-and-keys/app.rb says why). Roda checks
# no host of its own: Rack::Protection's check stands outside it.
hosts = [URI(SesamExample.url("APP_URL")).host]
use Rack::Protection::HostAuthorization, permitted_hosts: hosts

run app.freeze
