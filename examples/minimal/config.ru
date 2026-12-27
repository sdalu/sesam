# frozen_string_literal: true

# Passwords alone: alice, added at boot with a password, signs in by
# POST /session/password {name, password}, reaches GET /secret, which
# sesam_user! keeps for a user, and signs out by DELETE /session. Run
# it from a bundle holding sesam, sinatra, sequel, sqlite3, rackup and
# a server: `SESAM_EXAMPLE=1 bundle exec rackup
# examples/minimal/config.ru` (SESAM_STORE=json for a JsonStore, an
# SQLite in memory else, both emptied at each boot);
# SESAM_EXAMPLE=1 lets it start on the fallbacks examples/support.rb
# gives, which anyone can read. For a real deployment: leave
# SESAM_EXAMPLE unset; set SESSION_SECRET (32 random bytes or more,
# kept across restarts) and SESAM_DATABASE_URL or SESAM_STORE_PATH,
# for the store kept across restarts; serve it over https; and name
# the hosts it answers (host_authorization, as examples/lan-and-keys
# does).

# alice is added at a boot only where the store holds no alice, so
# that a kept store keeps her own password and keys across restarts;
# a deployment gives users their passwords through invitations, not
# ALICE_PASSWORD.

require_relative "../support"
require_relative "app"

store = SesamExample.store
users = Sesam::Users.new(store)
unless users.named("alice") # a kept store keeps her as she is
    users.add("alice")
    users.password!("alice", SesamExample.secret("ALICE_PASSWORD"))
end

sesam = Sesam::Settings.new(
    store:, accept: %w[password],
    session: Sesam::Session.new(SesamExample.secret("SESSION_SECRET"),
                                lifetime: 7 * 86_400)
)
MinimalApp.set :sesam, sesam

run MinimalApp
