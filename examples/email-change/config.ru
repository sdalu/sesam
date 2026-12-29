# frozen_string_literal: true

# A change of mail address, confirmed: alice, signed in, asks for a
# new address (PUT /me/email {current, email}, her password confirming
# it; 202; an address that is none, or holds a control character,
# 422; past three asks a window, 429), and a link is mailed (printed)
# to it; its token posted
# (POST /email/confirm {token}) sets the address and tells the old
# one. README's two routes, run whole: test/readme_email_change_test.rb
# runs README's copy. On Sequel alone, the addresses being a table of
# the application's database, made after sesam's. Run it from a
# bundle holding sesam, sinatra, sequel, sqlite3, rackup and a server:
# `SESAM_EXAMPLE=1 bundle exec rackup examples/email-change/config.ru`;
# SESAM_EXAMPLE=1 lets it start on the fallbacks examples/support.rb
# gives, which anyone can read. For a real deployment: leave
# SESAM_EXAMPLE unset; mail, never print (the server's output is a
# log, and a link printed there is a credential in it), the link to
# the application's own page; set SESSION_SECRET and
# SESAM_DATABASE_URL, the database kept, APP_URL, the base of the
# link mailed, whose host is the one it answers, and PROXIES, the
# addresses of the proxies its clients come through, empty for none
# (examples/minimal says why).

# alice is added at a boot only where the store holds no alice, so
# that a kept store keeps her own password and keys across restarts;
# a deployment gives users their passwords through invitations, not
# ALICE_PASSWORD.

require "uri"

require_relative "../support"
require_relative "app"
require_relative "hooks"

store = SesamExample.sequel
store.db.create_table?(:emails) do # kept with the database
    String :user, primary_key: true
    String :address
    String :pending
    String :pending_address
end
users = Sesam::Users.new(store)
unless users.named("alice") # a kept store keeps her as she is
    users.add("alice")
    users.password!("alice", SesamExample.secret("ALICE_PASSWORD"))
    store.db[:emails].insert(user: "alice", address: "alice@example.org")
end
SesamExample.let_go(store) # before the server forks

# The link's base and the one host served, APP_URL's: Sinatra refuses
# (403) a request naming another (Host, X-Forwarded-Host or Forwarded)
# before any route runs (examples/lan-and-keys/app.rb says why).
base = SesamExample.url("APP_URL")
hosts = [URI(base).host]
EmailChangeApp.set :base_url, base
EmailChangeApp.set :host_authorization, { permitted_hosts: hosts }

settings = Sesam::Settings.new(
    store:, sign_in: %w[password],
    proxies: SesamExample.proxies, # those clients come through
    invitation: { sessions: :end }, # an administrator's (Users#invite)
    session: Sesam::Session.new(SesamExample.secret("SESSION_SECRET"),
                                lifetime: 7 * 86_400),
    fresh_for: 600 # how recent a sign-in confirms (seconds)
)

run Sesam::Web::SinatraExtension.bind(
    EmailChangeApp, settings:, hooks: EmailChangeHooks.new
)
