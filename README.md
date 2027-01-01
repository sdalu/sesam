# sesam

Who may use a small Rack application, and how they prove it.

## At a glance

The host application requires a front for the gate and the sign-in
routes, `sesam/web/sinatra_extension` on Sinatra,
`sesam/web/rack_middleware` on bare Rack or `sesam/web/roda_plugin`
on Roda (the shared layer, `sesam/web`, needs Rack alone), and
`sesam/passkey` beside the core for WebAuthn; both are optional.

```text
┌──────────────────────────────────────────────┐
│ the host application                         │
│                                              │
│ Replies: answer · refusal                    │
│ Hooks: changed · notify · profile · named    │
│ reachable? · send_invitation · ...           │
└───────────────────────┬──────────────────────┘
                        │
                        ▼
   ┌────────────────────┴───────────────────┐
   │ sesam/web (optional require)           │
   │                                        │
   │ Endpoint · Api · the sign-in routes    │
   │ fronts: Sinatra · Rack · Roda          │
   └────────────────────┬───────────────────┘
                        │
                        ▼
       ┌────────────────┴───────────────┐  ┌────────────────────┐
       │ the core                       │  │ sesam/passkey      │
       │                                │  │                    │
       │ Settings · Access · Credential │  │ (optional require) │
       │ Users · Passkeys · Session     │◄─│ WebAuthn           │
       │ Throttle · Spent · Networks    │  └────────────────────┘
       │ Forwarded · Password           │
       └────────────────┬───────────────┘
                        │
                        ▼
     ┌──────────────────┴──────────────────────┐
     │ a store                                 │
     │                                         │
     │ SequelStore: the application's database │
     │ JsonStore: a JSON file of its own       │
     │                                         │
     │ users · user_keys · user_addresses      │
     │ invites · passkeys · totps · spent      │
     │ user_sessions                           │
     └─────────────────────────────────────────┘
```

## Guides

- [The parts](docs/modules.md): what each class of sesam is for
- [Passwords and sessions](docs/sessions.md): how a password is kept and a session is signed
- [Proxies and who is calling](docs/proxies.md): the caller behind proxies, the LAN, keys and the callers sesam tells
- [Counting failures](docs/limits.md): the failures counted and their limits, in one process or several
- [Users](docs/users.md): users, invitations, keys and generations
- [The command](docs/command.md): users managed from the command line, in an application's own command
- [Passkeys](docs/passkeys.md): WebAuthn registering and signing in
- [The fronts](docs/fronts.md): mounting sesam on Sinatra, Rack or Roda, and what an application calls
- [The routes](docs/routes.md): every route sesam answers, and its limits
- [Replies and hooks](docs/hooks.md): how answers render and what an application hooks into
- [What sesam says](docs/refusals.md): the messages, their codes and values
- [Common configurations](docs/configurations.md): the settings for the usual ways to sign in, and what a user does who lost a password or a passkey
- [The settings](docs/settings.md): every setting of `Sesam::Settings`, its default and where it is described
- [Upgrading from 0.8.1](docs/upgrading.md): what changed from 0.8.1, and how to move an application

## Installing

Ruby ≥ 3.4; depends on `rack` (3.2.8 or later) and `base64`; a
SequelStore also on `sequel` (5.100 or later, refused below:
`Sesam::SEQUEL_LEAST`; on SQLite, `sqlite3` 2.10.2 or later), passkeys
on `webauthn`, a front on its framework (`sinatra`, `roda`; bare Rack
needs none), which the application adds to its own Gemfile.

```ruby
# Gemfile
gem "sesam", github: "sdalu/sesam"
```

## A minimal config.ru for each front

How each front mounts sesam: [The fronts](docs/fronts.md).

On Sinatra, a password sign-in and a route for a user alone, run
whole in
[examples/minimal](https://github.com/sdalu/sesam/tree/v0.15.0/examples/minimal):

```ruby
require "sesam/web/sinatra_extension"

class MinimalApp < Sinatra::Base
    register Sesam::Web::SinatraExtension
    set :protection, except: :json_csrf

    get("/secret") { sesam.answer({ user: sesam.user! }) }
end

MinimalApp.set :host_authorization, { permitted_hosts: hosts }

run Sesam::Web::SinatraExtension.bind(MinimalApp, settings:)  # in config.ru
```

On bare Rack, examples/rack runs the same sign-in in front of a Rack
application of its own, from its config.ru:

```ruby
require "sesam/web/rack_middleware"

use(Sesam::Web::RackMiddleware, settings:)
run RackExampleApp.new
```

On Roda, examples/roda loads the plugin from its config.ru, on a
class of its own, before that class is frozen:

```ruby
require "sesam/web/roda_plugin"

app = Class.new(RodaExampleApp)
app.plugin(Sesam::Web::RodaPlugin, settings:)
run app.freeze
```

## Known shortfalls

- A password's length is counted in code points, not in what a person
  counts as characters, and a password is hashed as typed: the same
  word spelled in two Unicode forms (an accent composed or not) is two
  passwords. Normalising it would make every kept hash a stranger.
- Users are listed in the store's order: a JsonStore's by code point,
  a database's by its collation, so names differing in case may come
  in another order on each.
- A read a later write depends on (a user's generations in a
  transaction, an identity, an invitation's check) locks the user's
  row (`Store#locked`: `SELECT ... FOR NO KEY UPDATE` on PostgreSQL,
  `FOR UPDATE` on MySQL), while the gate's reads (a key's owner, a
  session's generations) take no lock and open no transaction. The
  suite runs on SQLite and JsonStore alone, which serialize every
  write. It passed whole on MariaDB 12.3.4 (2027-01-01, by hand), the
  migrations run from nothing and from several versions, and writers
  racing (2026-12-31); PostgreSQL and Oracle's MySQL were never run:
  try a copy of the database first.

- `sesam.same_origin!` takes the request's `Host` for the
  application's own, which only Sinatra's host authorization vouches
  for, and outside
  development Sinatra permits every host unless told
  (`set :host_authorization, permitted_hosts: [...]`). Without it, a
  page served under a name that resolves to the application (DNS
  rebinding) passes as the application's own; nothing in the request
  can tell it apart, and such a page could read the answers anyway.
- A browser that sends neither `Sec-Fetch-Site` nor `Origin` on a
  write (none current does) passes `sesam.same_origin!` as a program
  does.
  A server on the same host whose address is on the LAN needs no
  browser at all: it calls as a program, as any LAN address may.
- A link asked for is mailed after its invitation's transaction
  commits, off the request (Settings#outbox): no writer waits for the
  mail, but a mail that fails leaves the user with no link (the one
  made is withdrawn), the failure said on the server's output alone.
  It costs them no invitation: no link is made over one still open. A
  process killed outright while it mails withdraws nothing: the link,
  mailed or not, holds back another until it lapses.
- A JsonStore rewrites its whole file on each change and reads it
  whole in each transaction: made for a household's users, not
  thousands. Its lock holds between processes of one machine; a
  network filesystem's locks are not to be trusted. An application's
  own tables are not in its transactions, so a hook's audit row is
  kept apart from the change.
