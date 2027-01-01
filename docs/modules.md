# The parts

Back to the [README](../README.md).

What each class of sesam is for, and the guide that describes it. An
application makes a store, a Session and the Settings, and mounts a
front; the rest serves these, and can be used without the web layer.

## What to require

`require "sesam"` loads the core, without Sequel, WebAuthn or a web
framework. The rest is asked for, its gem in the application's Gemfile
(`rack` comes with sesam):

| Require | Gives | Gem |
| --- | --- | --- |
| `sesam` | the core, JsonStore included | none |
| `sesam/sequel` | `SequelStore`, `Sesam.migrate` | `sequel`, 5.100 or later; on SQLite, `sqlite3`, 2.10.2 or later |
| `sesam/passkey` | `Passkey`, the WebAuthn ceremonies | `webauthn` |
| `sesam/cli` | `CLI`, users managed from the command line | none |
| `sesam/import` | `Import`, passwords and keys held before sesam | none |
| `sesam/web` | the gate and the routes, with no front | none |
| `sesam/web/routes` | `Web::Routes`, sesam's routes listed | none |
| `sesam/web/sinatra_extension` | the front for Sinatra | `sinatra` |
| `sesam/web/rack_middleware` | the front for bare Rack | none |
| `sesam/web/roda_plugin` | the front for Roda | `roda` |

A front loads `sesam/web`, which loads `sesam`.

## Configuration and callers

| Class | What it is for | Guide |
| --- | --- | --- |
| `Settings` | what the application tells sesam: store, networks, roles, limits | [Settings](settings.md) |
| `Services` | what changes while it serves: the counters and the outbox | [Limits](limits.md) |
| `Outbox` | runs the notices and mails after the answer | [Hooks](hooks.md#after-the-answer-the-outbox) |
| `Access` | who is calling: a user, the LAN, the application, or refused | [Proxies](proxies.md#who-is-calling) |
| `Forwarded` | the address of each hop in a Forwarded header (RFC 7239) | [Proxies](proxies.md#the-caller-behind-proxies) |
| `Throttle` | failures counted per key over a window, in memory | [Limits](limits.md) |
| `SharedThrottle` | the same, shared by the processes of one machine | [Limits](limits.md#several-processes) |

The Settings are frozen once made; what changes is held apart, in their
Services.

## Users and stores

| Class | What it is for | Guide |
| --- | --- | --- |
| `Users` | users by name: passwords, API keys, invitations, LAN addresses | [Users](users.md) |
| `Passkeys` | each user's passkeys, by credential id: the public keys alone | [Passkeys](passkeys.md) |
| `Totps` | each user's authenticator app, its codes used once | [Proxies](proxies.md#a-second-proof) |
| `Spent` | the challenges and tokens spent, so that none serves twice | [Links](fronts.md#one-shot-links) |
| `SequelStore` | all of these in the application's Sequel database | [Stores](users.md#sequel-and-its-migrations) |
| `JsonStore` | all of these in a JSON file of their own | [Stores](users.md#the-json-store) |

`Sesam::CLI` manages all of these from the command line, in a command of
the application's ([The command](command.md)), and `Sesam::Import` brings
in what users held before ([Importing users](users.md#importing-users)).

- Both stores answer the same calls (`Sesam::STORE`).
- Users keeps each user's generations (`Users#gens`), renewed to end
  their sessions ([Generations](sessions.md#generations)).
- `Totps#spend!(enrolled, step)` spends a code's step on the enrolment
  it was checked against: an app removed and enrolled again takes no
  step of the old one.
- Spent keeps SHA-256 digests, until what they stand for would have
  lapsed and 5 minutes past it (`Spent::SKEW`): a process whose clock
  is behind finds them spent too.

## Proofs and sessions

| Class | What it is for | Guide |
| --- | --- | --- |
| `Password` | a password checked, and kept as an scrypt hash | [Passwords](sessions.md#passwords) |
| `Passkey` | the WebAuthn ceremonies: registering and signing in | [Passkeys](passkeys.md) |
| `Totp` | an authenticator app's codes (RFC 6238), its secret sealed | [Proxies](proxies.md#a-second-proof) |
| `Proofs` | the registry of the kinds of proof, below | [Proxies](proxies.md#what-each-kind-wants) |
| `Session` | a session as a signed cookie, holding no secret | [Sessions](sessions.md#sessions) |
| `Tokens` | signed tokens, each for one purpose, spent once | [Tokens](fronts.md#the-applications-tokens) |

- A new password is refused where it is not valid text, is shorter than
  12 characters or holds control characters.
- A session's cookie holds a name, the moment it was given and its
  user's generations.
- A token (`Tokens::PURPOSES`) is a one-shot link, a pending second
  proof, a passkey ceremony's challenge, a TOTP enrolment, a mailed
  code, or one of the application's (`app.WORD`).

Each kind of proof (`Proofs::ALL`) says the roles it can play. The
Settings' lists (`sign_in`, `second`, `confirm_only`) name the kinds an
application takes:

| Proof | Signs in | Asked second | Confirms a change |
| --- | --- | --- | --- |
| `password` | yes | no | yes |
| `passkey` | yes | yes | yes |
| `totp` | no | yes | yes |
| `code`, one mailed or sent | no | yes | yes |
| `fresh`, a recent sign-in | no | no | yes |

`fresh` is in no list: `fresh_for` says how recent, and it confirms only
a user who has nothing else to give
([Freshness](proxies.md#freshness)).

## The web layer

`Sesam::Web` is the gate and the sign-in routes, on Rack alone. A front
mounts them on a framework:

| Front | Mounted by | Guide |
| --- | --- | --- |
| `Web::SinatraExtension` | `register`, then `bind` | [Sinatra](fronts.md#sinatra) |
| `Web::RackMiddleware` | `use` | [Rack](fronts.md#rack) |
| `Web::RodaPlugin` | `plugin` | [Roda](fronts.md#roda) |

The routes are listed in [The routes](routes.md); an application changes
what they render and hears what they do through
[Replies and hooks](hooks.md).
