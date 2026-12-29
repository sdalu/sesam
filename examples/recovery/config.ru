# frozen_string_literal: true

# Recovery links: alice, known by the address alice@example.org, asks
# for a link from the sign-in screen (POST /session/recover {who},
# her login or her address); the mail is printed on the server's
# output, its link carrying the token after the `#`; spent on a new
# password (POST /session/invite {token, password}), which signs no
# one in, it lets her sign in with that one.
# Asked for an address nobody has, the answer is the same and nothing
# is mailed. What a spent link does to the account is its policy's
# (`recovery`), an administrator's invitation's apart (`invitation`),
# both written out below. Run it from a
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
# SESSION_SECRET, SESAM_DATABASE_URL or SESAM_STORE_PATH for the
# store kept, and PROXIES, the addresses of the proxies its clients come
# through, empty for none (examples/minimal says why).

# alice is added at a boot only where the store holds no alice, so
# that a kept store keeps her own password and keys across restarts;
# a deployment gives users their passwords through invitations, not
# ALICE_PASSWORD.

require "uri"

require_relative "../support"
require_relative "app"
require_relative "hooks"
require_relative "welcome"

store = SesamExample.store
users = Sesam::Users.new(store)
unless users.named("alice") # a kept store keeps her as she is
    users.add("alice")
    users.password!("alice", SesamExample.secret("ALICE_PASSWORD"))
end
SesamExample.let_go(store) # before the server forks
emails = { "alice" => "alice@example.org" }

# The link's base and the one host served: Sinatra refuses (403) a
# request naming another (Host, X-Forwarded-Host or Forwarded) before
# any route runs (examples/lan-and-keys/app.rb says why).
base = SesamExample.url("APP_URL")
hosts = { permitted_hosts: [URI(base).host] }
RecoveryApp.set :host_authorization, hosts
WelcomePage.set :host_authorization, hosts

settings = Sesam::Settings.new(
    store:, sign_in: %w[password],
    proxies: SesamExample.proxies, # those clients come through
    session: Sesam::Session.new(SesamExample.secret("SESSION_SECRET"),
                                lifetime: 7 * 86_400),
    fresh_for: 600, # how recent a sign-in confirms (seconds)
    # What a spent invitation does to the account, by who issued it:
    # an administrator (Users#invite) or the mailbox (a link asked for,
    # lasting an hour). Each ends the other sessions; with passwords
    # alone signing in, there is nothing else to say.
    invitation: { sessions: :end },
    recovery: { lasts: 3600, sessions: :end }
)

# The mail, printed here, a deployment's mailer in its place: true once
# it took the mail.
mail = lambda do |to, text|
    puts "mail to #{to}: #{text}"
    true
end

hooks = RecoveryHooks.new(emails:, base_url: base, mail:)
# The link's page, open to all: outside the gate, beside the application.
map("/welcome") { run WelcomePage }
run Sesam::Web::SinatraExtension.bind(RecoveryApp, settings:, hooks:)
