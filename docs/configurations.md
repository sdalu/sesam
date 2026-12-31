# Common configurations

Back to the [README](../README.md).

The settings for the usual ways to sign in, each to copy and adapt, and
what its users do once they lose a password, a passkey or a phone.
Every setting is described in [The settings](settings.md).

## Choosing one

| Configuration | Lost password | Lost passkey or phone | Lost both |
| --- | --- | --- | --- |
| [Password](#password) | a link | — | — |
| [An address, no login](#an-address-no-login) | a link | — | — |
| [Password or passkey](#password-or-passkey) | the passkey, or a link | the password, or a link | a link |
| [Password, then passkey](#password-then-passkey) | a link and the passkey | an administrator | an administrator |
| [Password, then an app's code](#password-then-an-apps-code) | a link and the code | an administrator | an administrator |
| [Passkey alone](#passkey-alone) | — | a link | — |
| [No mail](#no-mail) | the passkey | the password | an administrator |
| [Home network](#home-network) | an administrator | — | — |
| [Programs alone](#programs-alone) | — | — | — |

- *A link* is a recovery link, asked for on the sign-in page and
  mailed: whoever reads the mailbox can use it.
- *An administrator* issues an invitation (`users.invite("alice")`) and
  hands it over: it asks for no proof, and drops what its policy says.
- *Or* means either is enough; *and*, that both are wanted.

Two questions choose among them:

1. Must a stolen password or mailbox not be enough? Then ask a second
   proof: *Password, then passkey* or *Password, then an app's code*,
   an administrator being the way back for a lost one.
2. Must users get back in with nobody's help? Then *Password or
   passkey*, or *Password*, and the mailbox is a way in.

A second proof that a recovery link did without would protect nothing
from a stolen mailbox, so sesam always asks for the one a user holds.

## What they share

Below, `store` is the application's ([Stores](users.md#stores)), and:

```ruby
require "sesam/passkey"  # where passkeys are used

session = Sesam::Session.new(ENV.fetch("SESSION_SECRET"),
                             lifetime: 30 * 86_400)
proxies = []             # those clients come through; [] for none

# Where passkeys are used: the origin and the handle, kept for good, the
# handle random, once (openssl rand -hex 32).
passkey = Sesam::Passkey.new("https://app.example.org", name: "Example",
                             handle: ENV.fetch("PASSKEY_HANDLE"))

# Where an authenticator app is used: a secret of its own.
totp = Sesam::Totp.new(ENV.fetch("TOTP_SECRET"), issuer: "Example")
```

A configuration with `recovery:` mails links, and is given hooks that do
(`hooks:`, beside `settings:`); the others are given none of these:

```ruby
class MailHooks < Sesam::Web::Hooks
    def initialize(emails:, mail:)
        super()
        @emails = emails  # { "alice" => "alice@example.org" }
        @mail = mail      # what sends a text to an address
    end

    # Whatever the address's case, and nobody where two share it.
    def named(_ctx, text)
        found = @emails.select { |_, email| email.casecmp?(text) }.keys
        found.first if found.one?
    end

    def reachable?(_ctx, name) = @emails.key?(name)

    def send_invitation(_ctx, name, token)
        @mail.call(@emails.fetch(name),
                   "https://app.example.org/welcome##{token}")
        true  # handed over; anything else withdraws the link
    end
end
```

- `/welcome` is the application's page that spends the link, outside the
  gate ([Public pages](fronts.md#public-pages)).
- A user's first way in is an administrator's invitation:
  `users.add("alice")`, then `users.invite("alice")`.
- `sign_in_named: true` lets a user type their address in place of their
  login, wherever a password signs in. `named` then decides whose
  password is checked: read [Signing in by an
  address](hooks.md#signing-in-by-an-address) first.
- With `api_keys: true` besides, `invitation:` and `recovery:` each say
  `keys: :drop` or `keys: :keep` too.

## Password

```ruby
settings = Sesam::Settings.new(
    store:, session:, proxies:, fresh_for: 600,
    sign_in: %w[password],
    invitation: { sessions: :end },
    recovery: { lasts: 3600, sessions: :end }
)
```

- A stolen password, or the mailbox, is enough to take the account.
- [examples/recovery](https://github.com/sdalu/sesam/tree/v0.14.1/examples/recovery)
  runs it.

## An address, no login

Users type their email address and a password, and never see the name
sesam keeps them by, which is drawn at random:

```ruby
settings = Sesam::Settings.new(
    store:, session:, proxies:, fresh_for: 600,
    sign_in: %w[password], sign_in_named: true,
    invitation: { sessions: :end },
    recovery: { lasts: 3600, sessions: :end }
)
```

The name is drawn once, and the address kept beside it by the
application, `emails` standing for its table (the address unique in it,
whatever its case):

```ruby
name = SecureRandom.uuid
users.add(name)
emails[name] = "carol@example.org"
token = users.invite(name)  # mailed to that address
```

- An address changes in that table alone: the user keeps their name, so
  their sessions, their keys and the application's rows on them. Change
  it once a link mailed to the new one is opened, and tell the old one:
  [examples/email-change](https://github.com/sdalu/sesam/tree/v0.14.1/examples/email-change)
  does both.
- Why the address is not the name itself: a name changed is a user made
  anew ([Renaming a user](users.md#renaming-a-user)), and an address
  given up may be another person's later.
- `named` signs users in here: read [Signing in by an
  address](hooks.md#signing-in-by-an-address) first.
- Show the address, not the name: the hook `profile` adds it to what
  `GET /session` and the invitation's check answer
  (`{ email: @emails[name] }`).
- With passkeys or an authenticator app besides, a device lists the
  account under the random name. The page may put the address in the
  options' `user.name` and `user.displayName` before it calls
  `credentials.create`: sesam checks neither. An app's entry is named in
  the `uri` that `POST /totp/secret` answers.
- A stolen password, or the mailbox, is enough to take the account.

## Password or passkey

Either signs in alone. What most sites want:

```ruby
settings = Sesam::Settings.new(
    store:, session:, proxies:, fresh_for: 600, passkey:,
    sign_in: %w[password passkey],
    invitation: { sessions: :end, passkeys: :drop,
                  password_on_passkey: :drop },
    recovery: { lasts: 3600, sessions: :end, passkeys: :keep,
                password_on_passkey: :drop }
)
```

- A stolen password, or the mailbox, is enough to take the account.
- A link may add a passkey beside those kept, so whoever reads the
  mailbox once gains a lasting way in, the passkeys of the account's
  owner still working. The password they had does not
  (`password_on_passkey: :drop`), so an owner who types it learns of
  the link. Mail a notice of each change
  (`notify`, `:passkey_added`), and list the passkeys on the account's
  page, where its owner sees one not theirs and removes it.
- `passkeys: :keep` in `recovery:` spares a user who only forgot a
  password from registering every device again. A lost device then signs
  in still, until its user removes its passkey (`DELETE /passkeys/:id`):
  say so on the page a link ends on. `:drop` removes them all.
- Do not add `second: %w[passkey]`: a link would then ask for the
  passkey, a lost one included.

## Password, then passkey

The passkey, or a security key, is asked after the password:

```ruby
settings = Sesam::Settings.new(
    store:, session:, proxies:, fresh_for: 600, passkey:,
    sign_in: %w[password], second: %w[passkey],
    invitation: { sessions: :end, passkeys: :drop },
    recovery: { lasts: 3600, sessions: :end }
)
```

- Neither a stolen password nor the mailbox is enough.
- A user holding no passkey signs in with the password alone, until they
  register one.
- A lost passkey is an administrator's invitation, which drops it
  (`passkeys: :drop`): have users register two.
- The page tells before the link is spent: `POST /session/invite/check`
  answers `second: ["passkey"]`.
- With `sign_in: %w[password passkey]`, a passkey also signs in alone.
  Both policies then say `password_on_passkey` too.

## Password, then an app's code

```ruby
settings = Sesam::Settings.new(
    store:, session:, proxies:, fresh_for: 600, totp:,
    sign_in: %w[password], second: %w[totp],
    invitation: { sessions: :end, totp: :drop },
    recovery: { lasts: 3600, sessions: :end }
)
```

- Neither a stolen password nor the mailbox is enough. A code typed into
  a false page can be used there at once; a passkey cannot.
- A user with no app set up signs in with the password alone. To want
  one of everyone, see
  [An app wanted of everyone](hooks.md#an-app-wanted-of-everyone).
- A lost phone is an administrator's invitation, which drops the app
  (`totp: :drop`).
- [examples/totp](https://github.com/sdalu/sesam/tree/v0.14.1/examples/totp)
  runs it, without the links.

## Passkey alone

```ruby
settings = Sesam::Settings.new(
    store:, session:, proxies:, fresh_for: 600, passkey:,
    sign_in: %w[passkey],
    invitation: { sessions: :end, passkeys: :drop },
    recovery: { lasts: 3600, sessions: :end, passkeys: :drop }
)
```

- There is no password to steal, forget or reuse; the mailbox is enough
  to take the account.
- A link registers a new passkey, and `passkeys: :drop` removes those
  held before, a lost one among them.

## No mail

An application that sends none, for people who know one another:

```ruby
settings = Sesam::Settings.new(
    store:, session:, proxies:, fresh_for: 600, passkey:,
    sign_in: %w[password passkey],
    invitation: { sessions: :end, passkeys: :drop,
                  password_on_passkey: :drop }
)
```

- No mailbox is a way in: `POST /session/recover` is 404.
- The administrator hands the invitation over by a way they trust, and
  makes sure of who asks.

## Home network

Whoever is on the network is admitted; from elsewhere, users sign in and
programs send a key:

```ruby
settings = Sesam::Settings.new(
    store:, session:, proxies:, fresh_for: 600,
    lan: ["192.0.2.0/24"], api_keys: true,
    sign_in: %w[password],
    invitation: { sessions: :end, keys: :drop }
)
```

- The network proves nobody: `sesam.user!` refuses a caller admitted by
  it alone, so guard with it what a guest must not do.
- List every proxy in `proxies:`: one left out, on the network itself,
  may pass its clients for callers of the network
  ([Listing the proxies](proxies.md#listing-the-proxies)).
- An administrator hands the keys out (`users.key`). With `own_keys: true`
  besides, each user makes and removes their own, signed in
  ([Managing API keys](routes.md#managing-api-keys)).
- [examples/lan-and-keys](https://github.com/sdalu/sesam/tree/v0.14.1/examples/lan-and-keys)
  runs it behind a proxy.

## Programs alone

An API nobody signs in to from a browser:

```ruby
settings = Sesam::Settings.new(store:, api_keys: true)
```

- Each program is a user with a key: `users.add("backup")`, then
  `users.key("backup")`, shown once.
- A key lost or leaked is replaced: `users.key` for a new one, then
  `users.unkey(name, id)`.
- A key has no expiry and no rights of its own. The caller says which
  user, not which key: one user a program lets the application keep both
  by name.
