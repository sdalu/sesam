# frozen_string_literal: true

# Recovery links: alice, known by the address alice@example.org, asks
# for a link from the sign-in screen (POST /session/recover {who},
# her login or her address); the mail is printed on the server's
# output, its link carrying the token after the `#`; spent on a new
# password (POST /session/invite {token, password}), which signs no
# one in, it lets her sign in with that one.
# Asked for an address nobody has, the answer is the same and nothing
# is mailed. What a spent link does to the account is the reset_*
# settings', written out below with sesam's defaults. Run it from a
# bundle holding sesam, sinatra, sequel, sqlite3, rackup and a
# server: `SESAM_EXAMPLE=1 bundle exec rackup
# examples/recovery/config.ru`, reached as app.example.org;
# SESAM_EXAMPLE=1 lets it start on the fallbacks examples/support.rb
# gives, which anyone can read. For a real deployment: leave
# SESAM_EXAMPLE unset; set APP_URL to where its
# pages are (the link is built from it, and its host is the one the
# application answers under), mail the link, never print it (the
# server's output is a log, and a link printed there is a credential
# in it, opening alice's account to whoever reads it),
# keep the addresses in a table of the application's, set
# SESSION_SECRET, and SESAM_DATABASE_URL or SESAM_STORE_PATH for the
# store kept.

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
RecoveryApp.set :emails, { "alice" => "alice@example.org" }

# The link's base and the one host served: Sinatra refuses (403) a
# request naming another (Host, X-Forwarded-Host or Forwarded) before
# any route runs (examples/lan-and-keys/app.rb says why).
base = SesamExample.url("APP_URL")
RecoveryApp.set :base_url, base
RecoveryApp.set :host_authorization, { permitted_hosts: [URI(base).host] }

RecoveryApp.set :sesam, Sesam::Settings.new(
    store:, sign_in: %w[password],
    session: Sesam::Session.new(SesamExample.secret("SESSION_SECRET"),
                                lifetime: 7 * 86_400),
    recovery: true,                # a link may be asked for
    recovery_for: 3600,            # and lasts an hour
    # What a spent link does to the account: a recovery link keeps the
    # password (spent on a new one, that one), the passkeys and the
    # app; an administrator's invitation (Users#invite) drops the
    # password and the app; either drops the API keys and ends the
    # other sessions.
    reset_password: "drop_unless_recovery",
    reset_passkeys: "keep",
    reset_totp: "drop_unless_recovery",
    reset_keys: "drop",
    reset_sessions: "end"
)

run Sesam::Web.bind(RecoveryApp)
