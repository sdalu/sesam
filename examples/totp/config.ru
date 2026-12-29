# frozen_string_literal: true

# An authenticator app (TOTP): alice, signed in by her password, asks
# for a secret (POST /totp/secret {current}, her password confirming
# it), shown once with its otpauth:// uri for the app to scan, and
# sets the app up by its first code (POST /totp {pending, totp}).
# Her password then answers 202 {second: ["totp"], pending}, and POST
# /session/second {pending, totp} with a code of the app gives the
# session. Run it from a bundle holding sesam, sinatra, sequel,
# sqlite3, rackup and a server: `SESAM_EXAMPLE=1 bundle exec rackup
# examples/totp/config.ru`; SESAM_EXAMPLE=1 lets it start on the
# fallbacks examples/support.rb gives, which anyone can read. For a
# real deployment: leave SESAM_EXAMPLE unset; set TOTP_SECRET
# (32 random bytes or more, its own: the apps' secrets are sealed
# under it, so it is kept as long as they are) and SESSION_SECRET,
# SESAM_DATABASE_URL or SESAM_STORE_PATH for the store kept, APP_URL,
# whose host is the one it answers, and PROXIES, the addresses of the
# proxies its clients come through, empty for none (examples/minimal
# says why).

# alice is added at a boot only where the store holds no alice, so
# that a kept store keeps her own password and keys across restarts;
# a deployment gives users their passwords through invitations, not
# ALICE_PASSWORD.

require "uri"

require_relative "../support"
require_relative "app"

store = SesamExample.store
users = Sesam::Users.new(store)
unless users.named("alice") # a kept store keeps her as she is
    users.add("alice")
    users.password!("alice", SesamExample.secret("ALICE_PASSWORD"))
end
SesamExample.let_go(store) # before the server forks

# The one host served, APP_URL's: Sinatra refuses (403) a request
# naming another (Host, X-Forwarded-Host or Forwarded) before any route
# runs (examples/lan-and-keys/app.rb says why).
hosts = [URI(SesamExample.url("APP_URL")).host]
TotpApp.set :host_authorization, { permitted_hosts: hosts }

settings = Sesam::Settings.new(
    store:, sign_in: %w[password], second: %w[totp],
    proxies: SesamExample.proxies, # those clients come through
    # An administrator's invitation (Users#invite) ends the other
    # sessions and drops the app: a lost phone locks nobody out.
    invitation: { sessions: :end, totp: :drop },
    session: Sesam::Session.new(SesamExample.secret("SESSION_SECRET"),
                                lifetime: 7 * 86_400),
    fresh_for: 600, # how recent a sign-in confirms (seconds)
    totp: Sesam::Totp.new(SesamExample.secret("TOTP_SECRET"),
                          issuer: "Example")
)

run Sesam::Web::SinatraExtension.bind(TotpApp, settings:)
