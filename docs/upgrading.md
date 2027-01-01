# Upgrading from 0.8.1

Back to the [README](../README.md).

sesam is before 1.0: 0.9.0 is not compatible with 0.8.1, and no old
name is kept as an alias. What 0.9.0 does not take is refused where it
is first met: a setting as a `Sesam::Error` when the Settings is made
(a `Sesam::Settings::Error`, or a `Sesam::Networks::Error` for a
network that does not parse), a front's configuration as a
`Sesam::Web::BindError` at boot. What it does take but now does
otherwise changes without an error, and is listed apart
([What changes without an error](#what-changes-without-an-error)).

## The settings

`accept`, `proofs` and the `reset_*` settings are gone: 0.9.0 works
nothing out of the objects given, and every list and policy is said as
it is meant.

Every setting, its default and where it is described:
[The settings](settings.md).

### Ways in and proofs

| 0.8.1 | 0.9.0 |
| --- | --- |
| `accept: %w[key ...]` (every way in that answers where unset) | `api_keys: true` (false unless given) |
| `accept: %w[password passkey]` | `sign_in: %w[password passkey]` (empty unless given) |
| `proofs: %w[totp]`, asked after a sign-in | `second: %w[totp]` |
| `proofs: %w[passkey]`, asked after a password | `second: %w[passkey]`, with `sign_in` naming `password` |
| `proofs: %w[passkey]`, kept to confirm a change and never asked after a sign-in | `confirm_only: %w[passkey]`, left out where `sign_in` or `second` names `passkey` already, which confirms by itself: naming it twice is refused at boot (`confirm_only: passkey, named in sign_in or second already`) |
| `proofs: %w[totp]`, kept to confirm a change and never asked after a sign-in (a `sesam_second_by` that leaves it out) | `confirm_only: %w[totp]`, which wants `totp:` |
| `proofs: %w[code]` | `second: %w[code]` (wants `second_by`), or `confirm_only: %w[code]`; both want `send_code` |

### Invitation and recovery policies

| 0.8.1 | 0.9.0 |
| --- | --- |
| `reset_sessions: "end"` | `sessions: :end`, in `invitation:` and in `recovery:` |
| `reset_keys: "drop"` | `keys: :drop`, said where `api_keys` is true |
| `reset_passkeys: "keep"` | `passkeys: :keep`, said where `passkey:` is given, not in `recovery:` under `second: %w[passkey]` |
| `reset_totp: "drop_unless_recovery"` | `totp: :drop` in `invitation:` alone: a recovery link never drops an app |
| `reset_password: "drop_unless_recovery"` | `password_on_passkey: :drop` in `invitation:`, `:keep` in `recovery:` |
| `recovery: true`, `recovery_for: 3600` | `recovery: { lasts: 3600, ... }`, from 1 to 86400 seconds, and wants `invitation:`; a direct `Users#invite(name, recovery: true)` lasts a day unless told (0.8.1: seven days), and longer is an `ArgumentError` |

### Cookies, freshness and networks

| 0.8.1 | 0.9.0 |
| --- | --- |
| `mount: ""` | `cookie_path: "/"`, the default; `""` is refused |
| `fresh_for` unset (600) | `fresh_for: 600`, given wherever a session is, at most its `lifetime` |
| `proxies:` left out | `proxies: [...]`, the proxies clients come through, given wherever a `session:` or a `lan:` is; `[]` says they connect directly. An application of API keys alone still leaves it out |
| `lan: ["fe80::/64"]`, or a `proxies` entry so | `lan: ["fe80::%em0/64"]`, one for each interface |
| cookies named `sesam_session` and `sesam_ceremony` unless given | `__Host-sesam_session` and `__Host-sesam_ceremony` unless given, the ceremony's followed by its kind (`__Host-sesam_ceremony_sign_in`) |
| `mount: "/app"`, the cookies' names left out | `cookie_path: "/app"`, and `Session.new` given both `cookie:` and `ceremony:`, neither beginning with `__Host-` |
| `Session.new(secret, lifetime: 1800)` | `marked_for:` given too where `lifetime` is under an hour: it is an hour unless given, never above `lifetime` |

### Limits

| 0.8.1 | 0.9.0 |
| --- | --- |
| `limits: { recover_by_name: 3 }`, links mailed a name a window | `recover_by_try: 3`, the same for one address asking |
| `limits: { recover_by_day: 10 }`, links mailed a name a day | `recover_by_try_day: 10`, the same for one address asking, and `recover_by_name_day: 30`, for all of them |

### What follows from the tables

- `proxies:` left out beside a session is refused at boot
  (`proxies: wanted with a session or a lan: ...`). Behind a proxy it
  did not name, an application counted every client as that proxy, and
  a stranger's wrong passwords refused them all. List it, the one on
  the same host (`127.0.0.1`, `::1`) included, and have it write
  Forwarded: one that writes X-Forwarded-For alone is a conflict once
  listed ([What changes without an
  error](#what-changes-without-an-error);
  [Listing the proxies](proxies.md#listing-the-proxies)).
- The names `recover_by_name` and `recover_by_day` are refused
  (`limits: not a limit: recover_by_name`). A name is counted with the
  address asking first, so that a stranger's asks spend their own share
  and not its owner's
  ([How often](routes.md#how-often)).
- An entry of `lan` or `proxies` inside `fe80::/10` naming no interface
  is refused (`Sesam::Networks::Error`), and one naming it matches the
  peers of that interface alone, where 0.8.1 matched a neighbour on any
  ([Link-local IPv6 addresses](proxies.md#link-local-ipv6-addresses)).
- A `__Host-` cookie, as both are by default, is dropped by the browser
  under any path but `/`, so one beside another `cookie_path` is
  refused at boot. The names given then are the application's own, and
  a sibling subdomain can set a cookie under them. Two applications of
  sesam on one host at `/` name their own, as they had to
  ([The cookies' names](sessions.md#the-cookies-names)).
- `drop_unless_recovery` of `reset_keys`, `reset_passkeys`,
  `reset_totp` and `reset_password` is two fields, `:drop` in
  `invitation:` and `:keep` in `recovery:` (`reset_totp` has none in
  `recovery:`). 0.8.1's defaults, written out where every field
  answers (`api_keys: true`, `sign_in: %w[password passkey]`, a
  `passkey:` and `second: %w[totp]`, so that no passkey is asked
  second):

  ```ruby
  invitation: { sessions: :end, keys: :drop, passkeys: :keep,
                totp: :drop, password_on_passkey: :drop },
  recovery: { lasts: 3600, sessions: :end, keys: :drop,
              passkeys: :keep, password_on_passkey: :keep }
  ```

- Where `second` names `passkey`, write `recovery:` without
  `passkeys`: a passkey asked second is a second factor, which a
  mailbox never takes off, so the field given is refused at boot
  (`recovery: passkeys: given, and second names passkey`), whatever
  the 0.8.1 setting said, and `reset_passkeys: "drop"` cannot be said
  for a link. `invitation:` keeps its `passkeys`.
- Where `second` names `passkey`, `passkeys: :keep` in `invitation:`
  leaves a user who lost their security key shut out: the invitation
  sets a password, and the sign-in asks the lost key again, as under
  0.8.1's
  `reset_passkeys: "keep"`. `Passkeys#clear` before the invitation
  brings them back, or `:drop`
  ([What a spent
  invitation does](proxies.md#what-a-spent-invitation-does)).
- Where `second` names `passkey`, and only there, a recovery link asks
  what 0.8.1's did not:
  - a user holding a passkey (a security key included) gives an
    assertion of it in `key`, over the challenge
    `POST /session/invite/key/challenge` answers (`{ token }`),
    beside the password, a wrong one being 403 `second_refused`;
  - the link adds no passkey beside a held one (403
    `recovery_passkey_held`, the link still open for a password),
    replacing one being an administrator's invitation.

  A user holding none is asked none, and where `second` does not name
  `passkey` a link asks nobody for one
  ([What a spent
  invitation does](proxies.md#what-a-spent-invitation-does)).

- `invitation:` and `recovery:` are Hashes of Symbols with no
  default: each names every field the other settings can answer, and
  no other (`keys` where `api_keys` is true, `passkeys` where
  `passkey:` is given, `totp` where a list names `totp`,
  `password_on_passkey` where `sign_in` names both `password` and
  `passkey`), so a missing or a stray field is refused, naming the
  issuer and the field (`invitation: keys: missing`). `invitation:` is
  wanted wherever `sign_in` names a way in; `recovery:` is off unless
  given, and wants a session, a `sign_in` and `invitation:`
  ([Proxies](proxies.md#what-a-spent-invitation-does)).
- `accept` filled itself in from the objects given. `sign_in`,
  `second` and `confirm_only` are each as given, and whatever any of
  them names confirms a change; `second` naming `passkey` wants
  `sign_in` to name `password`. A `second` naming `code`, or a kind
  no `sign_in` kind asks (by default only a password asks a second),
  wants the application's own `second_by`, or the boot is refused
  ([What a caller may present](proxies.md#what-a-caller-may-present)).
- A `lan` or `proxies` that is no list, `nil` among them, is refused.
- The lists and policies are no longer coerced. 0.8.1 read
  `accept: "password"` and `proofs: [:totp]` through `Array()` and
  `to_s`; each list is now an Array of Strings, and `sign_in:
  :password` is refused (`sign_in: an Array of Strings, not
  :password`). `api_keys` is `true` or `false`. A policy's values are
  Symbols (`sessions: :end`), where `reset_sessions: "end"` and `:end`
  were alike. `recovery: false` is refused (`recovery: a Hash, not
  false`): leave `recovery` out for none. `app` and `cookie_path` are
  still read through `to_s` (`app: :shop` is `"shop"`), then checked.
- `throttle` and `recovery_daily` are two counters: one object given
  as both is refused (`recovery_daily: the day's count needs its own
  counter, not the throttle`), its two limits being one otherwise.
- `Throttle.new` raises an `ArgumentError` unless its `window:` is a
  real, finite number above 0, where 0.8.1 took any: 0 or less turned
  every limit off, `nil` or a String raised at the second try.
- `store:` given as a callable yields its store to its block
  (`->(&block) { block.call(store) }`): one that returns without
  yielding is a `Sesam::Error` at each use, not at boot, and what it
  returns is not read.
- The cookies' names are checked where 0.8.1 took any String:
  `Session.new`'s `cookie:` and `ceremony:` are each an RFC 6265
  cookie name (a token: no space, no control, none of
  `( ) < > @ , ; : \ " / [ ] ? = { }`) and two different names, the
  session's not the ceremony's followed by a kind either (`app_second`
  beside `app`);
  `lifetime:` and `marked_for:` are whole seconds above 0 (a Float is
  an `ArgumentError`). `cookie_path` is `mount` renamed: 0.8.1
  already refused a path that was not from `/` of a URI path's
  characters but `;` and `,`. What is new is a `.` or `..` segment
  (`%2e` too), which a browser removes, and `""`, both refused as
  `cookie_path: a path from /`.
- Readers: `Settings#mount` is `Settings#cookie_path`; `Sesam::Accept`,
  `Settings#accept` and `Settings#proofs` are gone for
  `Settings#sign_in`, `#second`, `#confirm_only`, `#api_keys?`,
  `#invitation` and `#recovery`.

## A store of the application's own

A store is what answers every call of `Sesam::STORE`, and 0.9.0 adds
one: `after_rollback { }`, its block run where the transaction or the
savepoint it was registered in keeps nothing, never on a commit nor
outside a transaction ([Transactions](users.md#transactions)). A
store written for 0.8.1 lacks it and is refused, by `Settings.new`
(`store: not a store: it lacks after_rollback`), Users and Passkeys,
with an error naming the calls it lacks. sesam's own
stores, `SequelStore` and `JsonStore`, answer it.

## The core's calls

What an application calls below the web layer, and what 0.9.0 now
refuses of it:

- `Sesam.migrate` raises `Sesam::Error` inside a transaction, and,
  with a step to do, on a database made with `servers:` (shards, or a
  primary and its read replicas) and on one of a type it has no lock
  for (it has one for SQLite, PostgreSQL and MySQL): call it before
  opening a transaction, and migrate through a connection made without
  `servers:`, to the primary. Users whose names must
  change are refused before any step, the database left as it was, and
  after a run that failed it is called again on a new database object
  ([Sequel and its migrations](users.md#sequel-and-its-migrations)).
- `Session#held_from(env, cookie_path, now:)` and `#name_from(env,
  cookie_path, now:)` take the path the cookie was given for.
- `Passkey.new` refuses an origin no ceremony works at: an IP address,
  a wildcard, a user, a query, a fragment, a default port or one not in
  plain decimal, an upper-case scheme or host, a host not in ASCII (its
  punycode is written)
  ([The origin and the names](passkeys.md#the-origin-and-the-names)).
- `Passkey#registration_for` excludes the user's passkeys alone for a
  passkey, so that a security key can become one; a security key's
  registration excludes both, as before.
- `Passkey#register!`, and `POST /passkeys` (422
  `passkey_not_registered`), refuse an `id` or `rawId` that is not the
  attested credential id in base64url without padding, as browsers
  write it. An id already kept stays as it is.
- `Totps#enrol` raises `Totps::Error` for a name spelled otherwise
  than it is kept: seal and enrol under `Users#named`'s spelling.
- `Users#address!` refuses a link-local IPv6 address without its
  interface, one that never matched a caller: write `fe80::aa%em0`,
  and take off one kept without it with `unaddress!`. Its code,
  `address_link_local`, is one more for an application translating
  `Sesam::MESSAGES`.
- `Users#address!` refuses bytes that are no text as it does any other
  text that is no address: a `Users::Error` (`address_malformed`), where
  0.8.1 let Ruby's own `ArgumentError` through. A key's label
  (`Users#key`) loses them, and its control characters.
- `Users#invite` raises an `ArgumentError` for `seconds:` that are no
  finite number above 0, and `Users#unkey` reads an id in decimal
  alone (`"010"` is key 10, where 0.8.1 removed key 8).
- On MySQL and MariaDB a SequelStore's transactions are `READ
  COMMITTED`: a server keeping a binary log keeps one of rows
  (`binlog_format` `ROW` or `MIXED`)
  ([On MySQL and MariaDB](users.md#on-mysql-and-mariadb)).
- A block given to a store's `after_commit` or `after_rollback` runs
  once the transaction has ended and the store is let go of, and all of
  them run though one raises, the first failure raised after them; 0.8.1
  ran none after it. On Sequel this holds in a transaction of the
  store's ([Transactions](users.md#transactions)).
- `Sesam::Outbox#close` ends an outbox: an application that makes its
  settings anew in a running process closes the one it leaves.
- `SequelStore#rollback!` raises `Sequel::Rollback`, which Sequel's own
  transaction catches, where it raised `Sesam::Rollback`: inside a
  transaction the application opened on its database it undoes that one,
  which answers nil, and `rescue Sesam::Rollback` around it catches
  nothing. `JsonStore#rollback!` raises `Sesam::Rollback` still, caught
  by its own transaction.
- `Password::BOUNDS` stops at N = 2^20 (1 GiB at r 8), and N is below
  2^(16r). A hash an application had made at 2^21 or 2^22 matches
  nothing: its user is sent an invitation.

## The web layer

0.8.1 had Sinatra alone; 0.9.0 has three fronts over one shared
layer, each given the same `settings:`, `hooks:` and `replies:`,
checked once into a `Sesam::Web::Endpoint` ([The fronts](fronts.md)).
`hooks:` and `replies:` are sesam's own where left out.

| Front | Require | Form |
| --- | --- | --- |
| Sinatra | `sesam/web/sinatra_extension` | `register Sesam::Web::SinatraExtension` in the class; `run Sesam::Web::SinatraExtension.bind(App, settings:, hooks:, replies:)` last in config.ru |
| Rack | `sesam/web/rack_middleware` | `use(Sesam::Web::RackMiddleware, settings:, hooks:, replies:)`, then `run App.new` |
| Roda | `sesam/web/roda_plugin` | `app.plugin(Sesam::Web::RodaPlugin, settings:, hooks:, replies:)` before `app.freeze` |

Rack's parentheses are needed: a `settings:` ending a line takes the
next line for its value. `require "sesam/web"` is the shared layer,
which needs Rack alone.

| 0.8.1 | 0.9.0 |
| --- | --- |
| `require "sesam/web"`; `register Sesam::Web` | the front's require and form, above |
| `set :sesam, settings`; `run App` | `settings:` of `bind`, `use` or `plugin`; `bind` refuses a class that set `:sesam` |
| `set :sesam_replies, Mod` | `replies:`, a `Sesam::Web::Replies`; `bind` refuses a class that set `:sesam_replies` |
| hooks as `sesam_*` methods of the application | `hooks:`, an instance of a `Sesam::Web::Hooks` subclass |
| `sesam_admit!`, `sesam_user!`, ... | `sesam.admit!`, `sesam.user!`, ...: Sinatra's `sesam`, Rack's `env["sesam.api"]`, Roda's `r.sesam` |
| `settings.sesam` in a route | `sesam.settings` |

Every `sesam_NAME` helper of 0.8.1 that is no hook is `sesam.NAME` of
the request's one `Sesam::Web::Api`: `admit!`, `answer`, `body`,
`caller`, `confirm!`, `fresh!`, `link`, `open?`, `refuse`,
`same_origin!`, `sign_in`, `spend!`, `tell`, `token`, `user!` and
`who`.

### Hooks

The hooks are the public methods of one object of the application's,
`class MailHooks < Sesam::Web::Hooks` built with its own data
(`MailHooks.new(emails:)`), shared by every request and frozen at
boot. Each loses its `sesam_` prefix and takes the request's Context
first (`ctx.request`, `ctx.settings`, `ctx.api`):

```ruby
changed(ctx, change, store)          notify(ctx, name, kind, **data)
second_by(ctx, name, first, usable)  confirm_by(ctx, name, usable, kind)
send_code(ctx, name, code, why)      profile(ctx, name)
named(ctx, text)                     reachable?(ctx, name)
send_invitation(ctx, name, token)    recovery_asked(ctx, name, store)
```

A hook no longer runs as the application: no Sinatra settings,
helpers or status (`halt`, `params`, `settings`) are its own, and
what it needs is data of the hooks object. A hook the outbox runs
(`notify`, `named` for a link, `reachable?`, `send_invitation`,
`recovery_asked`) runs on a worker, off the request's thread and
asynchronously: `notify` once its change is kept, and any of them
possibly before the answer is rendered or sent, which never waits for
it. Its `ctx.api` refuses what reads the caller or writes an answer
(`admit!`, `user!`, `confirm!`, `sign_in`, `token`, `body`...) with a
`Sesam::Error` ([Replies and hooks](hooks.md#replies-and-hooks)).

Two hooks that hand something over answer `true` once they have, and
nothing else counts. 0.8.1 took what they returned as it came, so a
hook ending on its mailer's call, whatever that returns, now fails
with no error raised:

- `send_invitation(ctx, name, token)`: 0.8.1 ignored its result.
  Anything but `true` now withdraws the invitation just kept, as
  raising or the outbox's timeout does: the link mailed stops
  working (404 `invitation_closed`), its user asking again, and the
  server's output says `sesam: no link for alice:
  send_invitation returned NilClass`, the class and never the
  value. End the hook on `true`.
- `send_code(ctx, name, code, why)`: 0.8.1 sent a code unless the
  hook returned `nil` or `false`. Anything but `true` is now 422
  `code_not_sent`, a String (a message id) included: no `sent`
  token is given for a code nobody is known to have received.

Recovery and codes also need their hooks written, or boot is
refused (`Sesam::Web::BindError`): `reachable?` and
`send_invitation` where `recovery:` is given (`named` and
`recovery_asked` stay optional), and `send_code` where any list
names `code`, with `second_by` too where `second` does. 0.8.1 left
the defaults standing, which mailed no link and sent no code.

What the hooks are given and answer is checked where 0.8.1 coerced it,
so renaming a hook is not enough:

- A hook left by a `throw` (a framework's `halt` or redirect) is a
  `Sesam::Error`, and so is a block of `sesam.confirm!` or
  `sesam.spend!` left by one, by a `return` or by a `break`: its
  transaction is rolled back, where 0.8.1 kept it and skipped what
  followed (the recovery links withdrawn, `changed`, the notice).
  `sesam.refuse` in a block and `ctx.api.refuse` in a hook refuse;
  a redirect goes after the call
  ([Changing in the
  confirmation](fronts.md#changing-in-the-confirmation)).
- `profile` names none of sesam's keys on either of its routes, `GET
  /session` and an invitation's check: `name`, `via`, `how`, `by`,
  `password`, `confirm`, `origin`, `sign_in`, `expires_at` and `second`
  raise `Sesam::Error` on both, where 0.8.1 refused on each those it
  answered itself. A subscription's end is another name than
  `expires_at`.
- `profile` and `confirm_by` are called for a user alone: `profile` no
  more with `nil` for a LAN address no user has, `confirm_by` no more
  where its user can give nothing.
- `usable`, handed to `second_by` and to `confirm_by`, is a frozen
  copy: appending to it or deleting from it raises `FrozenError`;
  answer a new Array.
- `second_by` answers an Array of kinds `second` names, `[]` for none.
  0.8.1 took `nil` for none and a lone String through `Array()`;
  anything else now raises `Sesam::Error` (`second_by returned a
  NilClass, not an Array`), the request failing as any hook raising
  does, and so does a kind `second` does not name (`second_by: code,
  not in Settings#second`). A kind its user cannot give is still
  dropped.
- `confirm_by`, and the `by:` of `sesam.confirm!`, name kinds a list
  names, or `fresh`: any other raises `Sesam::Error`. `fresh`, a
  recent sign-in, is among `usable` only for a user who can give
  nothing a body carries, where 0.8.1 offered it beside every other
  kind: named beside a password it is dropped, and named alone for a
  user who has one it is 403 `confirmation_unavailable`.
- `within:` of `sesam.fresh!` and `sesam.confirm!` is a whole number
  of seconds from 1 to the session's `lifetime`, `ArgumentError`
  otherwise, where 0.8.1 took any; `fresh_for` stands in where it is
  not given.

### Replies

`set :sesam_replies, Mod` becomes `replies:`, an instance of a
`Sesam::Web::Replies` subclass. Its `answer(ctx, data)` and
`refusal(ctx, failed)` no longer set `content_type` and `status` as
the application did: each returns `[media type, body]`, two Strings,
and sesam sets the status (a refusal's own) and every other header.

The `failed` a refusal is given is a `Sesam::Web::Refused`, and its
status is `failed.status`. 0.8.1's was a `Sinatra::Error`, which
also answered `http_status`; 0.9.0's is a plain `StandardError`, so
a renderer reading `failed.http_status` raises `NoMethodError` on
every refusal.

A renderer writes nothing of the answer: one that signed its caller
in, or set a cookie, through `ctx.api` raises
`Sesam::Web::AnswerError`, as does a `refusal` renderer that raises a
refusal in its turn, and a refusal the close of a body sesam discards
raises; none is answered as a refusal.

### What boot refuses

Each is a `Sesam::Web::BindError`: a public method of the hooks
object that is no hook, a hook that cannot take the arguments above
(a `notify` without `**` among them), a hook a setting needs left at
its default (`send_invitation` where recovery is on), a hook no
setting would call, a hooks object or a Replies overriding a public
method of Object (`freeze`, `respond_to?`, `to_json`...), a
`sesam_*` method left on a Sinatra class, and a class that set
`:sesam` or `:sesam_replies`. Helpers of a hooks object are private.

## A Sinatra application, before and after

config.ru in 0.8.1:

```ruby
require_relative "app"

store = Sesam::JsonStore.new("users.json")
hosts = ["app.example.org"] # the hosts it answers
MinimalApp.set :host_authorization, { permitted_hosts: hosts }

MinimalApp.set :sesam, Sesam::Settings.new(
    store:, accept: %w[password],
    session: Sesam::Session.new(ENV.fetch("SESSION_SECRET"),
                                lifetime: 7 * 86_400)
)

run MinimalApp
```

and in 0.9.0:

```ruby
require_relative "app"

store = Sesam::JsonStore.new("users.json")
hosts = ["app.example.org"] # the hosts it answers
MinimalApp.set :host_authorization, { permitted_hosts: hosts }

settings = Sesam::Settings.new(
    store:, sign_in: %w[password],
    proxies: [], # those clients come through: here, none
    invitation: { sessions: :end },
    session: Sesam::Session.new(ENV.fetch("SESSION_SECRET"),
                                lifetime: 7 * 86_400),
    fresh_for: 600
)

run Sesam::Web::SinatraExtension.bind(MinimalApp, settings:)
```

app.rb in 0.8.1:

```ruby
require "sinatra/base"
require "sesam/web"

class MinimalApp < Sinatra::Base
    register Sesam::Web

    before do
        sesam_same_origin!
        sesam_admit! unless sesam_open?
    end

    get("/secret") { sesam_answer({ user: sesam_user! }) }
end
```

and in 0.9.0:

```ruby
require "sinatra/base"
require "sesam/web/sinatra_extension"

class MinimalApp < Sinatra::Base
    register Sesam::Web::SinatraExtension
    set :protection, except: :json_csrf

    get("/secret") { sesam.answer({ user: sesam.user! }) }
end
```

The `register` is the front's, the `before` gate filter is deleted,
and `set :protection, except: :json_csrf` is added (both below). The
Rack and Roda forms are in the README and
[The fronts](fronts.md).

A request is dispatched once, through one front: two sesam
applications under one `Rack::Cascade`, one handed the request by
another's route, or a Sinatra route calling `call(env)` raise
`Sesam::Web::AnswerError` at the second dispatch. Applications that
would hand a request to one another are mounted side by side with
`map`, each answering its own paths
([Refusals and exceptions](fronts.md#refusals-and-exceptions)). On
bare Rack, a cascade keeps its fall-through as one dispatch: one
`RackMiddleware` in front of a `Rack::Cascade` of the applications,
none behind a sesam of its own:

```ruby
use(Sesam::Web::RackMiddleware, settings:)
run Rack::Cascade.new([Pages, Api])
```

## What changes without an error

- Every request the application receives is gated by the front
  before any filter, route or `public/` file of the application's
  runs: the cross-site check (`same_origin!`), then `admit!`. The
  application writes no gate of its own, so the 0.8.1 `before` filter
  is deleted, not kept. A page that must answer a caller not signed
  in is another application, mounted outside the gate with `map` in
  config.ru. On bare Rack a `map` beside a `use` at the top level of
  one builder is still behind it: the `use` goes inside the branch of
  the application it gates:

  ```ruby
  map("/welcome") { run WelcomePage }
  map("/") do
      use(Sesam::Web::RackMiddleware, settings:)
      run App.new
  end
  ```

- Sinatra's JsonCsrf is turned off (`set :protection, except:
  :json_csrf`, as every example does): it answers a JSON reply to a
  cross-site request carrying no Origin with a text/plain `403
  Forbidden`, in place of what sesam said, its own 403 `cross_origin`
  among them, and `sesam.same_origin!` refuses a cross-site write
  already
  ([Sinatra's own protections](fronts.md#sinatras-own-protections)).
- An exception other than a refusal, raised in an application's
  route, drops the writes the request made before it: a route that
  called `sesam.sign_in` and then raised answers its 500 with no
  session cookie. What an error block writes itself reaches its
  answer. A refusal carries no write of the application's either: a
  `sesam.sign_in` before a refusal, or after it in an after filter or
  hook, sets no cookie on it
  ([Refusals and exceptions](fronts.md#refusals-and-exceptions)).
- Every session ends once at the upgrade: a session's cookie is signed
  for its path, and one 0.8.1 gave opens nothing, whatever its name.
  Everyone signs in again, then, and at each later change of
  `cookie_path` ([The cookie](sessions.md#the-cookie)). What reads the
  cookies by name beside sesam (a proxy's rule, a test) reads the new
  ones, `Session#cookie` and `#ceremony_name(kind)`, a passkey
  ceremony having a cookie for each kind. `Session#ceremony_in` takes
  the kind after the env.
- A request with a non-empty `Upgrade` (or a protocol in Rack 3's
  `rack.protocol`) is checked as a write: a WebSocket opened by a page
  of another origin is 403 `cross_origin`, where any GET passed. A
  proxy that sets `Upgrade` on every request
  (`proxy_set_header Upgrade websocket;`) has a link followed from
  another site refused so: it forwards the client's own
  (`$http_upgrade`), and none where there is none. One ending TLS
  forwards the scheme too (`proto=https`), or Chrome's WebSocket from
  the application's own page is refused
  ([Upgrades](proxies.md#upgrades)).
- An invitation created more than five minutes ahead of the clock is
  not open, as a session or a token issued so is not: one made while the
  server's clock ran ahead opens nothing once it is set right (404
  `invitation_closed`) until its moment comes. Issue another.
- A user renamed by hand as 0.8.1's README said, their `passkeys` and
  `totps` rows moved to the new name, can use neither: delete those
  rows, and they register and enrol again
  ([Renaming a user](users.md#renaming-a-user)).
- A JsonStore's document is read as UTF-8 whatever the process's
  locale. A label 0.8.1 rewrote under a Latin-1 locale had its accents
  doubled, and stays so until it is corrected by hand. A new
  `PATH.lock` takes the document's mode and group; one there already
  keeps its own, so where two accounts share a document, `chgrp` and
  `chmod` it once.
- A rewrite of the document keeps its group, where 0.8.1 gave it the
  directory's or the writer's. Written by an account that is no member
  of that group, it is left with no access for a group: put each account
  that writes it in the group ([The JSON store](users.md#the-json-store)).
- A SQL database that never completed step 5, 6 or 7 (`duplicate
  column name`, `table totps already exists`) completes when migrated.
  One past step 9 whose `spent` table has no index on `expires_at`, a
  run having stopped between the two, works, and gains it only by hand
  (`add_index :spent, :expires_at`).
- A second step inside a transaction the application holds around the
  request counts its wrong proofs, and answers them (403).
- A user removed while a route of sesam's runs for them is answered as
  gone (401, 404 `invitation_closed` or `pending_closed`), where it
  could be a 403, a 409, a 422 `user_unknown` or a 500.
- Recovery turned off refuses the links mailed before (404
  `invitation_closed`); it does not revoke them, so they open again
  if recovery returns within their `lasts`. Once every process serves
  with recovery off and the outboxes have drained,
  `settings.with_users(&:revoke_recovery_links!)` revokes them
  ([Proxies](proxies.md#what-a-spent-invitation-does)). A link
  0.8.1 issued keeps the expiry stored with it: one made by a direct
  `Users#invite(name, recovery: true)`, seven days by default, opens
  until then, past a day, so a revocation planned on a day's `lasts`
  does not cover it. 0.9.0 issues none longer than a day (`seconds:`
  above 86400 is an `ArgumentError`).
- Check what the store holds before deploying: an administrator's
  invitation now deletes what its user holds of a kind the settings do
  not declare, each time one is spent, whatever 0.8.1's `reset_*` said.
  Their passkeys go where no `passkey:` is given (0.8.1's default,
  `reset_passkeys: "keep"`, kept them), their API keys where
  `api_keys` is false, their authenticator app where no list names
  `totp`, and their password where `sign_in` names no `password`. A
  kind survives only if declared, and a declared one follows its
  policy ([What a spent
  invitation does](proxies.md#what-a-spent-invitation-does)).
- A recovery link drops nothing undeclared, and is refused instead
  (403 `recovery_unavailable`, `by: "totp"`, at its check and at its
  spend, the link still open) while its user holds an app no list
  names: 0.8.1 spent it on the mailbox alone. An administrator's
  invitation is the way back, and drops the app.
- Three 0.8.1 policies have no 0.9.0 form. `reset_totp: "drop"` took
  the app off at a recovery link too, which now never drops one: it
  asks the app's code (`totp`) where a list names it, and a user who
  lost the phone needs an administrator's invitation.
  `reset_passkeys: "drop"` cannot be said for `recovery:` where
  `second` names `passkey` (above).
  And a `"keep"` of `reset_passkeys`, `reset_keys`, `reset_totp` or
  `reset_password` for an administrator's invitation holds only for a
  kind declared, as said above. Every other value of every `reset_*`
  is a field of `invitation:` or `recovery:`, where its field is
  answered: with `api_keys` false there is no `keys`, and with no
  `passkey:` given no `passkeys`, so a `"drop"` of either cannot be
  said for a `recovery:` link, which keeps API keys and passkeys of a
  kind not declared (and a password `sign_in` no longer names), where
  an administrator's invitation deletes them.
- `fresh_for` and the `Session`'s `marked_for` are told, as the tables
  above say: a Settings with a session and no `fresh_for` is refused,
  and a `Session` of a lifetime under an hour with no `marked_for` is
  an `ArgumentError`, where each had a default of its own.
- X-Forwarded-For, which 0.8.1 never read, now checks Forwarded, and a
  deployment whose proxies write the two apart loses what it relied
  on:
  - From a declared proxy, an X-Forwarded-For with no Forwarded, or
    naming another client than Forwarded does, is a conflict: no one
    is admitted on the LAN, and every route counting failures by
    address (a sign-in, a second proof, an invitation looked up, a
    link asked for...) answers 400 `forwarded_conflict` where it
    first counts, before it checks any proof. What a route refuses
    before it counts still answers first: on a route that reads its
    body before it counts (`POST /session/password`,
    `/session/second`), a body that is no JSON object is 422
    `body_not_object`, even from a conflicting proxy, where one that
    counts first (`POST /session`, `/session/challenge`,
    `/session/invite/check`, `/session/link`) answers 400
    `forwarded_conflict`. A
    proxy that writes X-Forwarded-For writes Forwarded too, naming
    the same client, or stops writing it.
  - From a LAN peer that is no declared proxy, a request carrying
    either header is no longer admitted on the LAN, where 0.8.1
    admitted it as the peer: list that proxy in `proxies`
    ([X-Forwarded-For](proxies.md#x-forwarded-for)).
- An IPv4 peer a dual-stack socket reports as `::ffff:192.0.2.9` was
  already compared as `192.0.2.9`. What is new is the entries: one
  written so (`::ffff:192.0.2.0/120`) is `192.0.2.0/24` in `lan` and
  `proxies`, where 0.8.1 kept it as written and it matched no peer.
  An IPv6 network holding every such address (`::/0`) is refused when
  the Settings is made, as a `Sesam::Networks::Error`, since no IPv4
  peer matches it: give the IPv4 networks beside the IPv6 ones.
- `Access#client(env)` is gone: what it answered, the caller counted
  and admitted on the LAN, is `settings.access.reading(env).client`,
  which also says whether the headers conflict
  (`reading(env).conflict?`).

## From 0.9.1

- A database is migrated once more (migration 16, `users.locked_at`), a
  JSON store upgrades itself at its first read (format 11). Back it up
  first, and stop every process of 0.9.1 before: one still running reads
  the document no more, but a database it goes on serving, letting in a
  user the new one locked. Going back is the backup's. Nobody signs in
  again, but who acts as another (`how: "as"`), who asks for it again.
- A session given by a user acting as another ends with that user's own
  sessions, as they are signed out, locked or removed. An application
  making its cookie itself says whose it is: `session.cookie_for(name,
  path, gens:, how: "as", by: "alice", giver: users.gens("alice"))`,
  without which it admits no one.
- `Users#locked!(name)`, which holds a user's row for a transaction, is
  `Users#held!`, and `#row_locked` is `#row_held`: `lock!` and `locked?`
  are for a user kept out ([Locking a user](users.md#locking-a-user)).
- `user_locked` is one more code for an application translating them.
- `Users::Row`, which `Users#list` answers, has one more member,
  `locked`.
- A name holds 48 characters at most, where it held 32.

## From 0.14.1

- A database is migrated once more (migration 18, `passkeys.used_at`), a
  JSON store upgrades itself at its first read (format 13), which 0.14.1
  reads no more. Back it up first. A column of that name the application
  added is refused, nothing changed: rename it, then migrate again.
- `GET /passkeys` answers one more field, `used_at`, null until the
  passkey is used again.
- An application served by several processes (puma's `workers N`) may now
  have them count failures together, where each limit was multiplied by
  their number: `throttle:` and `recovery_daily:` are each given a
  `Sesam::SharedThrottle`, and `limits:` divided among the processes goes
  back to what it was ([Several
  processes](limits.md#several-processes)).

What changed in the releases between is in [their
notes](https://github.com/sdalu/sesam/releases).
