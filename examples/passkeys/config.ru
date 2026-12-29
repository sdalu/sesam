# frozen_string_literal: true

# Passkeys: alice, added at boot with a password, registers a passkey
# her authenticator stores (POST /passkeys/challenge {current}, then
# POST /passkeys {credential}), which then signs her in without her
# name; a security key registered so ({current, discoverable: false})
# signs no one in alone, and is asked after her password instead. The
# browser's side is navigator.credentials.create and .get, given the
# options these routes answer. Run it from a bundle holding sesam,
# sinatra, sequel, sqlite3, webauthn, rackup and a server:
# `SESAM_EXAMPLE=1 bundle exec rackup examples/passkeys/config.ru`,
# reached over https as app.example.org, the host and the passkeys'
# origin it falls back to; SESAM_EXAMPLE=1 lets it start on the
# fallbacks examples/support.rb gives, which anyone can read. For
# a real deployment: leave SESAM_EXAMPLE unset; set PASSKEY_ORIGIN to
# what the browser's address bar shows (https://HOST), never to change
# again, since passkeys are bound to it; set SESSION_SECRET, and
# SESAM_DATABASE_URL or SESAM_STORE_PATH for the store kept; APP_URL,
# whose host is the one it answers; and PROXIES, the addresses of the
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
PasskeysApp.set :host_authorization, { permitted_hosts: hosts }

settings = Sesam::Settings.new(
    store:, sign_in: %w[password passkey], second: %w[passkey],
    proxies: SesamExample.proxies, # those clients come through
    # An administrator's invitation (Users#invite) ends the other
    # sessions and drops the passkeys, a thief's among them, and the
    # password where it is spent on a passkey.
    invitation: { sessions: :end, passkeys: :drop,
                  password_on_passkey: :drop },
    session: Sesam::Session.new(SesamExample.secret("SESSION_SECRET"),
                                lifetime: 7 * 86_400),
    fresh_for: 600, # how recent a sign-in confirms (seconds)
    # A handle anyone reading this file knows, for an example alone: a
    # new application gives a random one of its own (openssl rand -hex
    # 32), kept; one with passkeys registered leaves its own as it is,
    # or every device registers again (docs/passkeys.md).
    passkey: Sesam::Passkey.new(
        SesamExample.url("PASSKEY_ORIGIN"), # the passkeys' origin, for good
        name: "Example", handle: "example/"
    )
)

run Sesam::Web::SinatraExtension.bind(PasskeysApp, settings:)
