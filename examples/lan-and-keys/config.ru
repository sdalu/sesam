# frozen_string_literal: true

# LAN trust and API keys behind a proxy: the proxy runs on this host
# (127.0.0.1) and writes Forwarded; a caller whose address it names on
# the LAN (192.0.2.0/24) is admitted as lan:ADDR, a name and not a
# proof, so GET /status answers it and GET /me, for a user, does not.
# A key minted for alice when she is added is printed once; sent as
# `Authorization: Bearer KEY`, it is alice from anywhere. A browser
# signs in by password (POST /session/password). Run it from a bundle
# holding sesam, sinatra, sequel, sqlite3, rackup and a server:
# `SESAM_EXAMPLE=1 bundle exec rackup examples/lan-and-keys/config.ru`,
# behind the proxy; SESAM_EXAMPLE=1 lets it start on the fallbacks
# examples/support.rb gives, which anyone can read. For a real
# deployment: leave SESAM_EXAMPLE unset; mint keys by an
# administrator's command (Users#key), never at boot, since the
# server's output is a log and a key printed there is a credential in
# it; put its own hosts in app.rb's
# host_authorization, its networks in `lan` and its proxies'
# addresses in `proxies`; the proxy the client reaches answers only
# those hosts (a default server refusing the rest) and replaces the
# forwarded headers the client sent rather than pass them on (nginx:
# `proxy_set_header Forwarded "for=$remote_addr;proto=$scheme";` and
# `proxy_set_header X-Forwarded-Host "";`), since a header the client
# wrote is the client's to forge; set SESSION_SECRET, and
# SESAM_DATABASE_URL or SESAM_STORE_PATH for the store kept.

# alice is added at a boot only where the store holds no alice, so
# that a kept store keeps her own password and keys across restarts;
# a deployment gives users their passwords through invitations, not
# ALICE_PASSWORD.

require_relative "../support"
require_relative "app"
require_relative "hooks"

store = SesamExample.store
users = Sesam::Users.new(store)
unless users.named("alice") # a kept store keeps her and her keys
    users.add("alice")
    users.password!("alice", SesamExample.secret("ALICE_PASSWORD"))
    puts "key for alice: #{users.key("alice", label: "script")}"
end
SesamExample.let_go(store) # before the server forks
profiles = { "alice" => { team: "home" } }

settings = Sesam::Settings.new(
    store:, api_keys: true, sign_in: %w[password], app: "home",
    lan: ["192.0.2.0/24"], proxies: ["127.0.0.1"],
    # An administrator's invitation (Users#invite) ends the other
    # sessions and drops the API keys, one that leaked among them.
    invitation: { sessions: :end, keys: :drop },
    session: Sesam::Session.new(SesamExample.secret("SESSION_SECRET"),
                                lifetime: 7 * 86_400),
    fresh_for: 600 # how recent a sign-in confirms (seconds)
)

run Sesam::Web::SinatraExtension.bind(
    LanAndKeysApp, settings:, hooks: LanAndKeysHooks.new(profiles)
)
