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
# then open http://localhost:9292; SESAM_EXAMPLE=1 lets it start on
# the fallbacks examples/support.rb gives, which anyone can read. For
# a real deployment: leave SESAM_EXAMPLE unset; set PASSKEY_ORIGIN to
# what the browser's address bar shows (https://HOST), never to change
# again, since passkeys are bound to it; set SESSION_SECRET, keep the
# store, and name the hosts (as examples/lan-and-keys does).

require_relative "../support"
require_relative "app"

store = SesamExample.store
users = Sesam::Users.new(store)
users.add("alice")
users.password!("alice", SesamExample.secret("ALICE_PASSWORD"))

PasskeysApp.set :sesam, Sesam::Settings.new(
    store:, accept: %w[password passkey], proofs: %w[passkey],
    session: Sesam::Session.new(SesamExample.secret("SESSION_SECRET"),
                                lifetime: 7 * 86_400),
    passkey: Sesam::Passkey.new(
        ENV.fetch("PASSKEY_ORIGIN", "http://localhost:9292"),
        name: "Example", handle: "example/"
    )
)

run PasskeysApp
