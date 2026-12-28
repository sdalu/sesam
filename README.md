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
     │ invites · passkeys · totps              │
     └─────────────────────────────────────────┘
```

- [At a glance](#at-a-glance)
- [Passwords](#passwords)
- [Sessions](#sessions)
- [The caller behind proxies](#the-caller-behind-proxies)
- [Counting failures](#counting-failures)
- [Users](#users)
- [Passkeys](#passkeys)
- [Who is calling](#who-is-calling)
- [The routes](#the-routes)
- [What sesam says](#what-sesam-says)
- [Known shortfalls](#known-shortfalls)

- `Sesam::Password`: a password kept as an scrypt hash, its cost and
  salt beside it; checked in constant time; a new one refused when
  not valid text, shorter than 12 characters or holding control
  characters
- `Sesam::Session`: a session as a signed cookie holding a name, the
  moment it was given and its user's generations, no secret; a passkey
  ceremony's challenge carried in a cookie of its own, as a token
- `Sesam::Tokens`: sesam's one token service, each token for one
  purpose (`Tokens::PURPOSES`: a one-shot link, a pending second proof,
  a TOTP enrolment, a mailed code, an application's `app.WORD`), bound
  to its user's generations, signed, and spent once in the store
- `Sesam::Forwarded`: the `for` of each hop of a Forwarded header (RFC
  7239), as an address
- `Sesam::Throttle`: failures counted per key over a window, in memory
- `Sesam::SequelStore`, `Sesam::JsonStore`: where users and passkeys
  are kept: the application's Sequel database (`require "sesam/sequel"`,
  with the `sequel` gem, 5.100 or later), or a JSON file of their own;
  either answers the same calls
- `Sesam::Users`: users by name in a store: passwords, API
  keys, single-use invitations, the LAN addresses each is known at,
  their generations (`Users#gens`), renewed to end their sessions
- `Sesam::Passkeys`: each user's passkeys: the public half of a key
  pair, by credential id
- `Sesam::Passkey`: the WebAuthn ceremonies, registering and signing in
  (`require "sesam/passkey"`, with the `webauthn` gem)
- `Sesam::Totp`: an authenticator app's codes (RFC 6238), its shared
  secret sealed at rest; `Sesam::Totps`: each user's enrolment, in a
  store, its codes used once, a step spent on the enrolment it was
  checked against (`spend!(enrolled, step)`, by its id): one removed
  and made again takes no step of the old
- `Sesam::Proofs`: the proof registry, every kind of proof sesam knows
  (`Proofs::ALL`: password, passkey, totp, code, fresh, each a
  `Sesam::Proof` saying the roles it plays: first, second, confirm),
  which the role lists name (`Settings#sign_in`, `#second`,
  `#confirm_only`), each wanting what it says
- `Sesam::Spent`: challenges and tokens spent, kept in the store
  (table `spent`, their SHA-256) until they would have lapsed, and a
  skew (`Spent::SKEW`, 5 minutes) past it, so that a process whose
  clock is behind finds them spent too
- `Sesam::Settings`: what the application tells sesam: its store,
  networks, its role lists, its Session and Passkey, its limits;
  frozen, the running counters and outbox held apart
  (`Sesam::Services`)
- `Sesam::Access`: who is calling: a user by key or session, the LAN,
  the application itself, or refused
- `Sesam::Web`: the gate and the sign-in routes (`require
  "sesam/web"`, with Rack alone), and their three fronts: Sinatra's
  (`require "sesam/web/sinatra_extension"`, with the `sinatra` gem),
  bare Rack's (`sesam/web/rack_middleware`) and Roda's
  (`sesam/web/roda_plugin`, with the `roda` gem)

Ruby ≥ 3.4; depends on `rack` (3.2.8 or later) and `base64`; a
SequelStore also on `sequel` (5.100 or later, refused below:
`Sesam::SEQUEL_LEAST`), passkeys on `webauthn`, a front on its
framework (`sinatra`, `roda`; bare Rack needs none), which the
application adds to its own Gemfile.

```ruby
# Gemfile
gem "sesam", github: "sdalu/sesam"
```

## Passwords

```ruby
require "sesam"

kept = Sesam::Password.digest("a long enough password")
# => "scrypt$16384$8$1$SALT$HASH"
Sesam::Password.match?("a long enough password", kept)  # => true
Sesam::Password.refusal("short")
# => #<data Sesam::Message code=:password_too_short,
#           values={shortest: 12}>
```

`match?` reads the cost from the hash, so a hash made at another cost
still checks. A right password whose hash is weaker than
`Password::COST` (less work, N*r*p, or less memory, N) is kept again
at it; one as strong or stronger is kept as it is. Anything not an
scrypt hash as `digest` writes it (six fields, the cost in plain
decimal) matches nothing, and so does one
whose cost is out of bounds (`Password::BOUNDS`: N a power of two
from 2^10 to 2^22, r and p from 1 to 16; `digest` refuses the same)
or the KDF refuses: `match?` never raises over what is kept.

## Sessions

```ruby
session = Sesam::Session.new(secret, lifetime: 30 * 86_400,
                             cookie: "app_session",
                             ceremony: "app_ceremony")
attributes = session.cookie_for("alice", "/app", how: "password",
                                gens: users.gens("alice"))
# set it as the response's `app_session` cookie (Rack's set_cookie)
session.held_from(env)  # => Held(name: "alice", issued: MILLISECONDS,
                        #         how: "password", by: nil,
                        #         sessions: GEN, given: GEN)
session.forget("/app")  # the attributes that drop it
```

The secret (32 bytes or more of randomness: a String any shorter is
an ArgumentError, from `Session.new` as from `Tokens.new`) must
outlive the process. The token service is the session's, made from
that secret under a key of its own (`Settings#tokens`, nil where no
session is given). The two cookie names (`sesam_session` and
`sesam_ceremony` unless told) are apart and each a cookie name as
RFC 6265 has it, no space nor any of `()<>@,;:\"/[]?={}`, or
`Session.new` raises an ArgumentError: one name for both would have
every passkey ceremony overwrite the session.

To rotate the secret, give `[current, *previous]` in its place:
cookies and tokens are signed under the current one and read under
any, so no one is signed out; drop the previous one once the longest
session it signed has lapsed (`lifetime`). A mailed code's digest is
under the current secret alone (`Tokens#digest`): a code sent just
before the rotation is refused, and the user asks for another; it
lasts minutes, so nothing more is lost. `Sesam::Totp.new` takes the
same: a sealed app secret names its key, opens under whichever it
is, and is sealed again under the current one at its next code
accepted, so the previous key is dropped once every enrolment has
served a code since.

A session says how it was given (`how`, one `Session.how?` takes): by
its user's own proof, `password` or `passkey` (the proofs playing
`first` in `Proofs::ALL`), followed by a second one where the
application asks for it, the pair written `F+S` (`password+totp`;
those playing `second` are `passkey`, `totp` and `code`; every one is
in `Proofs.hows`; `Held#proofs` and `Caller#proofs` split it), or
on their behalf by the application, `link` or `as`, with `by` naming
who gave it. Those two are marked (`Held#marked?`): they last
`marked_for` (an hour unless `Session.new` is told; one longer than
`lifetime` raises, told or not, so a `lifetime` under the hour needs
a `marked_for` given), and
sesam's routes that change a way in refuse them. A session lasts what
the settings say when it is read: one whose expiry lies past its
issue plus the current `lifetime` (`marked_for`, for a marked one)
is refused, so lowering either shortens the sessions already given.

A session is given under its user's generations (`Users#gens`: 16
random base64url characters each, `sessions`, `given` and `ways`),
and its cookie carries the first two, as
`NAME:ISSUED_MS:SESSIONS:GIVEN:HOW:BY`, signed under a key derived
from the secret for session cookies, so that no token passes for one.
The format before generations (`NAME:ISSUED_MS`, under the secret
itself) is not read: upgrading to it signs everybody out once.

`Users#end_given!(name)` ends what was given on a user's behalf (a
marked session, a one-shot link, an application's token still
pending) and leaves their own sessions; `Users#end_sessions!(name)`
ends both. Each writes a new random generation, so a session given
the very millisecond before ends too, and a name removed and added
again holds none of the old sessions. `Users#uninvite(name)`
withdraws their open invitations, a mailed recovery link among them;
`Users#recovery_withdrawn!(name)` their recovery links alone, an
administrator's invitation kept. Every change of a way in, whoever
makes it, calls the latter in its transaction and renews the user's
ways generation: `Users#password!` and `#unpassword!`,
`Passkeys#add`, `#clear` and `#remove`, `Totps#enrol` and `#remove`,
an administrator's call included. A link mailed before opens nothing
after, a second step or a ceremony begun before closes, and a change
the user proved before is refused (409 `change_conflict`). An
application calls `#recovery_withdrawn!` when it changes the address
recovery mails to.
No one session or token is ended alone: none is stored.
A cookie is Secure, HttpOnly, SameSite=Lax, its path `cookie_path`
(`/` unless given; it scopes the cookies and routes nothing).
A forged, tampered or expired cookie reads as nil. Nothing on the
server holds a session: its holder decides whether the name still
counts, its `sessions` generation (and a marked one's `given`) against
the user's; `issued` serves `fresh_for`, and names the session a
confirmation's failures are counted by (`confirm_by_credential`, each
kind of proof apart: a right one forgets its own kind's count only).
The cookies' names default to `sesam_session` and `sesam_ceremony`;
changing one signs everybody out.

## The caller behind proxies

```ruby
Sesam::Forwarded.fors('for=192.0.2.60, for="[2001:db8::17]:4711"')
# => ["192.0.2.60", "2001:db8::17"]
```

A comma or a semicolon inside a quoted value splits nothing, and a hop
whose element is malformed (an unterminated quote, a parameter twice),
or whose address is followed by anything but a port (digits, or an
obfuscated `_name`), names no address (`""`), as one without a `for`
does.

Through two trusted proxies, the header grows left to right as each
one forwards; the application walks it from the right:

```text
client  203.0.113.10
  │
  ▼
outer proxy  198.51.100.10
  │
  ▼  Forwarded: for=203.0.113.10
local proxy  192.0.2.10
  │
  ▼  Forwarded: for=203.0.113.10, for=198.51.100.10
application

Forwarded: for=203.0.113.10, for=198.51.100.10
                             └───────────────┘
                                     a proxy: skip
           └──────────────┘
                   not a proxy: the caller

the walk starts at the right and stops here: what the client
itself might have written lands further left, never reached.
```

A hop with no `for` is `""`; one naming no address (`unknown`, an
obfuscated `_name`) is kept as written, which admits no one on the LAN.
Which hop to believe is the caller's: the rightmost not a proxy it
trusts. Failures are counted by that hop as it is written, so every
client a proxy writes as `unknown` shares one count, while an
obfuscated name, kept by the proxy for one client, has its own.

Every proxy listed in `proxies` must write Forwarded itself: the one
the client reaches replaces any the client sent, and one behind it
appends to what that one wrote. In nginx, at the proxy the client
reaches:

```nginx
proxy_set_header Forwarded "for=$remote_addr;proto=$scheme";
```

A proxy that passes the client's header through makes that header
trusted: its rightmost `for`, the caller, is then the client's to
write (a LAN address, to be admitted as the LAN), and so are its
`proto` and `host`, which say the scheme and the host the request
came by.

X-Forwarded-For alone never admits: it is read only to check
Forwarded, both read once for the LAN verdict and for the client
whose failures are counted.

- From a trusted proxy, X-Forwarded-For with no Forwarded is a
  conflict.
- From a trusted proxy with both, X-Forwarded-For is walked as
  Forwarded is, from the right past each proxy. Where its caller is
  another, or either walk finds no address, that is a conflict; the
  same caller in both is none.
- From a trusted proxy, a Forwarded whose rightmost hop is malformed
  (an unterminated quote swallowing the proxy's own hop) is a
  conflict: it names no client, and would be counted as one apart.
- Under a conflict, no one is admitted on the LAN, and whatever counts
  failures by address (signing in by password or passkey, a sign-in
  challenge, a second proof or a confirmation, an invitation looked up,
  a link asked for) answers 400 `forwarded_conflict` before it counts
  or checks anything: the client is not known, and one counted under
  what the client may have written could try without end. A key or a
  session admits as anywhere, and a route counting no address serves
  it.
- From a LAN peer that is no proxy, either header admits no one on
  the LAN: the peer is an undeclared proxy, or a client writing them.

## Counting failures

```ruby
throttle = Sesam::Throttle.new(window: 900)
throttle.failed!("try:alice@192.0.2.7")
throttle.blocked?("try:alice@192.0.2.7", 5)  # => false until 5
throttle.clear!("try:alice@192.0.2.7")
throttle.clear_prefix!("try:alice@")         # alice, from everywhere

now = Sesam::Throttle.now                 # the monotonic clock's
throttle.attempt!("try:alice@192.0.2.7", 5, now:)  # nil: counted
throttle.release!("try:alice@192.0.2.7", now)      # it held: taken back
```

`attempt!` counts a try before it is checked, in one step under the
throttle's lock, and answers the seconds to wait instead where the key
is at its limit, counting nothing: tries made at once are let through
the limit at most. sesam's routes count each try so, and take it back
once it held. A moment (`now:`) is the monotonic clock's
(`Sesam::Throttle.now`, the default), not the wall's: a clock stepped
back or ahead neither stretches a count nor wipes it.

Every count sesam keeps is in memory, in two counters the settings
hold: `throttle` (a quarter of an hour's window unless given) counts
failed sign-ins by name and address and by address, refused passkey
sign-ins and sign-in challenges by address, failed second proofs and
confirmations, invitation lookups, links asked by address and mailed
by name, codes sent by name and a code's guesses; `recovery_daily` (a
day's, never the `throttle` itself: it needs its own
counter) counts the links mailed a name. A restart forgets them all,
and each process counts apart, so N workers (puma's `workers N`)
multiply every limit by N. Either setting takes any object answering
`attempt!`, `release!`, `retry_in`, `clear!` and `clear_prefix!` as
`Sesam::Throttle` does, so processes may share one. A mailed code is
the exception that does not wait on them: its last guess spends its
token in the store.

## Users

```ruby
require "sesam/sequel"       # SequelStore and Sesam.migrate

db = Sequel.sqlite("app.db")
Sesam.migrate(db)            # sesam's tables, before the application's
store = Sesam::SequelStore.new(db)
# or, with no database: store = Sesam::JsonStore.new("users.json")
users = Sesam::Users.new(store, reserved: %w[root])

users.add("alice")
token = users.invite("alice")          # shown once; its digest kept
users.invitation(token).recovery       # => false: not a recovery link
# `seconds:` defaults to a week; a recovery link (`recovery: true`)
# lasts a day by default and at most a day (ArgumentError above).
users.accept_invitation(token) do |name|  # spent once, the block in it
    users.password!(name, "a long enough password")
end
users.uninvite("alice")                # their open links, withdrawn
users.recovery_withdrawn!("alice")     # their recovery links alone
users.recovering?("alice")             # => false: no recovery link open
users.withdraw_invitation(token)       # that one, open or not: 0 or 1
users.password_match?("alice", "a long enough password")  # => true
users.unpassword!("alice")             # even their last way in
key = users.key("alice", label: "script")                 # shown once
users.key_owner(key)                                      # => "alice"
users.key_identity(key)  # her Identity: key, row, key again, unlocked
users.address!("alice", "192.0.2.7")   # a LAN caller named, not proved
users.gens("alice")                    # => Gens(sessions, given, ways)
users.end_sessions!("alice")           # her sessions and tokens end
users.end_given!("alice")              # what others hold for her ends
users.remove("alice")                  # their ways in go with them
Sesam::Passkeys.new(store).clear("bob")  # a lost device: every passkey
```

Users and Passkeys take a store, never a database given bare (an
`Error` naming `SequelStore`). Both stores answer `all`, `first`,
`locked`, `count`, `insert`, `claim`, `update`, `delete`,
`delete_before`, `transaction`, `rollback!`, `in_transaction?` and
`after_commit` alike (lib/sesam/store.rb): a transaction opened
inside another joins it, and a `rollback!` anywhere in it undoes
the whole, which answers nil. `after_commit { }` runs its block once
the outermost transaction keeps its writes, never where it keeps
none (nor where a Sequel savepoint it was registered in rolls back
alone), and at once outside one: the cookie and the notice a change
gives wait there.
Each holds the keys of `Sesam::Store::KEYS` (a user's key digest, an
address, a passkey's id, one invitation per user...): `insert` on a
taken one raises `Sesam::Conflict`, `claim` answers false and writes
nothing. A store of the application's own answers these calls too.
A user removed takes their keys,
invitations, addresses and passkeys along in Users itself, as a file
has no foreign keys.

`Sesam::JsonStore.new(path)` keeps the seven tables as one JSON
document, made at the first write (mode 0600; a rewrite keeps the
file's mode, and its owner when written by root), its lock file
`PATH.lock` at the first use. A symlinked path is resolved once, so
writes reach its target. Each transaction reads the document fresh
under an exclusive lock on `PATH.lock`, and writes it whole only if
something changed: to a temporary file, synced, renamed over it, so
an interrupted write leaves the old one. A block left early (`return`,
`break`, `throw`) keeps its writes, as on Sequel; an exception keeps
none. Text JSON cannot hold (not UTF-8) is refused, an `Error`,
nothing written. Its `"sesam"` is the document's format, refused when
newer than this sesam's; an older one is upgraded to this sesam's and
written back at the first read, so that it is upgraded once, as a
database is migrated. One process keeps one JsonStore per file:
two on the same file, one used inside the other's transaction, wait
for each other forever. Its limits are in the known shortfalls.

On Sequel (`require "sesam/sequel"`), `Sesam.migrate` keeps its own
version (`sesam_schema`), apart from the application's migrations, and
refuses a database newer than this sesam. Its seven tables are
`users` (`name`, `password`, `created_at`, `name_key`,
`sessions_gen`, `given_gen`, `ways_gen`),
`user_keys`, `invites`, `user_addresses`, `passkeys`, `totps` and
`spent`, the first five made only where missing. `name_key` is the
name in lower case, unique; the three generations are 16 random
base64url characters each, filled for every user when migrated, as an
enrolment's `id` is, where missing only: a run again draws none anew,
and signs nobody out. An invitation is one per user (unique): when
migrated, a user's several rows become the newest open one, else the
newest, and two users whose names differ by case alone are refused,
an `Error` naming them, the database left as it was. The moments a
user's sessions once ended by (`sessions_since`, `given_since`) are
dropped (migration 10): generations alone end them. An invitation
says whether recovery issued it (`recovery`, migration 11), those
kept before an administrator's. Every open invitation not marked as
recovery's is then withdrawn (migration 14), since a recovery link
issued before 11 reads as an administrator's: once upgraded, an
administrator issues the open invitations again, once. A store
holding a user whose name `Users#add` would refuse now (not ASCII,
or outside `Users::NAME`: an older sesam took U+212A KELVIN SIGN for
k) is refused (migration 15), an `Error` naming each such name as
`inspect` shows it, nothing changed: such a name is found by no key,
so rename those users, then migrate again. sesam renames no one: give
the row a new `name` and its lower case as `name_key`, and the same
name to the `user` column of `user_keys`, `user_addresses`, `invites`,
`passkeys`, `totps` and of the application's own tables (where
foreign keys are enforced, insert the renamed row, move the others to
it, then delete the old one; in a JsonStore's document, edit the same
fields). A renamed user's passkeys answer with their old name's
handle, so they register again. A JsonStore's document is upgraded
alike, each of these steps, at its first read. Anything else the
application knows of a person (names, an email address) goes in a
table of its own keyed by `user`, a foreign key to `users` cascading
on delete, migrated after sesam's. A passkey's `public_key` is text
where a String would be `varchar(255)` (MySQL), an RSA key being
longer; SQLite's table is left as it is. A passkey's `label` may be
null, and the labels sesam once wrote as `unnamed` become null when
migrated. A passkey's `sign_count` is a 64-bit integer, WebAuthn's
counter being unsigned 32-bit, and `user_keys` and `passkeys` are
indexed on `user` (one index of the application's there already is
kept, and no second made); `invites` by its unique key on `user`
alone (`invites_user_key`), one invitation per user. Every moment
(`created_at`, an invitation's `expires_at` and `used_at`) is an
integer, milliseconds since the epoch, read the same whatever Sequel
timezone a process sets; sesam's objects give it back as a `Time`,
and its answers as ISO 8601 (`2026-11-17T13:50:46.640+01:00`).
Migrating a database whose moments were times reads each as the
migrating process does: run it with the Sequel timezone they were
written with, and on SQLite 3.35 or later.

A name is refused when a user's differs from it by case alone, and a
`reserved` one (strings or symbols) whatever its case. A name is ASCII
letters, digits and `_ . -`, which is what makes its case one rule in
every language, and it is found whatever its case: `named` gives the
spelling kept, a sign-in is under it, a passkey and an app are kept
under it (`Passkeys#add`, `Totps#enrol`), and failures under one name
in any case are counted as one. A call reading or changing what a
user holds (`Passkeys#of`, `#find`, `#clear`, `#remove`, `Totps#of`,
`#remove`, `Users#password?`, `#addresses_of`, their keys) acts on
the user the name finds whatever its case (`clear("Bob")` clears
bob's passkeys), and raises `Users::Error` (`user_unknown`) for a
name no user has, rather than answering as for one holding nothing;
the reads a sign-in or a session's check makes (`identity`,
`password_identity`, `gens`) answer nil for one, a user who may be
gone. A name `Users::NAME` refuses (holding anything but ASCII, or a
space) is malformed and finds no user, even one whose case folds to
an ASCII letter (U+212A KELVIN SIGN is no `k`), or that a store
comparing with padding would take for one (`alice `): it is counted
with every such name, and no sign-in by it clears that count. What
`Users` refuses is a `Users::Error`, whose
`said` is the Message ([What sesam says](#what-sesam-says)).

An invitation lasts a week unless told, and the newest withdraws
those still open: one per user, a key of the store, so of two issued
at once the one that meets the other is issued again, once, over it
(not inside a transaction of the caller's: a `Sesam::Conflict`
there). `invite` gives its block the token in the
transaction that issues it, and answers nil where the block rolls it
back (`store.rollback!`: a mail that could not be sent); a
`Sesam::Conflict` the block raises is the caller's, raised at once,
never met by issuing again. A recovery link (`recovery: true`) is not
issued over an open invitation, an administrator's or another
recovery link: nil, the block not run, checked in the transaction
that would withdraw it, so that of two asks at once the second
issues nothing rather than withdraw the link the first mailed.
`accept_invitation` runs its block in the same transaction:
what the block refuses leaves the invitation open. An invitation
spent or withdrawn is deleted, its row with it: two spending one at
once, the one that deletes no row spends nothing. A wrong password
and an unknown name take the same time, the name checked against a
decoy hash at `Password::COST`; a hash kept at another cost checks
in another time: a weaker one until its user's next right sign-in
rewrites it, a stronger one for good.

## Passkeys

```ruby
require "sesam/passkey"   # needs the webauthn gem

passkey = Sesam::Passkey.new("https://app.example.org",
                             name: "App", handle: "app/")
keys = Sesam::Passkeys.new(store)

options = passkey.registration_for("alice", keys)  # to the browser
# ... navigator.credentials.create answers `credential`
passkey.register!("alice", credential, options.challenge, keys,
                  label: "phone")

options = passkey.authentication                     # no name asked
# ... navigator.credentials.get answers `credential`
passkey.authenticate!(credential, options.challenge, keys,
                      stored: true)                  # => "alice"
```

[examples/passkeys](examples/passkeys) runs sesam's routes for both:
a passkey signing in without a name, and a security key asked after
a password.

The ceremony, in two calls:

```text
┌─────────┐               ┌───────────────┐   ┌─────────────┐
│ Browser │               │ Authenticator │   │ Application │
└────┬────┘               └───────┬───────┘   └──────┬──────┘
     │                            │                  │
     │  POST /session/challenge   │                  │
     │──────────────────────────────────────────────►│
     │                            │                  │
     │                            │ options + cookie │
     │◄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄│
     │                            │                  │
     │      credentials.get       │                  │
     │───────────────────────────►│                  │
     │                            │                  │
     │       the assertion        │                  │
     │◄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄│                  │
     │                            │                  │
     │ POST /session {credential} │                  │
     │──────────────────────────────────────────────►│
     │                            │                  │
     │                            │                  │──┐
     │                            │                  │  │ checked, spent
     │                            │                  │◄─┘
     │                            │                  │
     │                            │    cookie set    │
     │◄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄│
     │                            │                  │
```

The origin is what the browser's address bar shows: `https://HOST`
with an optional port, or `http://localhost`; anything else is
refused (`Sesam::Passkey::Error`). `name` is what the browser shows
when it asks for a finger; each user's handle is derived from
`handle` and their name, so changing it makes every device register
a second credential. The challenge between the two calls of a
ceremony is the caller's to carry: sesam's routes carry it as a
`ceremony.KIND` token (Tokens) in a cookie (Session#ceremony_for).
`authenticate!` answers nil for a signature, challenge, origin or
credential that is not right, and for a user handle returned that is
not the credential's owner's; `register!` raises `WebAuthn::Error`,
for a passkey whose authenticator did not verify its user too (the
options `registration_for` gives require it; a security key,
`discoverable: false`, is registered without).
What the store raises (`Passkeys#add`, `#seen!`, the lookup), and
what sesam's own code raises while the gem verifies, propagate from
both as they were rather than as a refused passkey: only what the
gem and its decoders raise on the answer is a refusal.
`authenticate!` refuses a security key's assertion whatever `stored`
is (a second factor, no proof of the person); `stored: true`, as
`POST /session` passes it, also wants a user handle returned.

`authentication` and `authenticate!` prove the person: the options
require their authenticator to verify them (a PIN, a finger), and the
check refuses an assertion it did not, with nothing to say otherwise.
A second step after a first proof wants possession of a device alone,
which is its own pair of calls: `possession(allow: ids)` for the
options (user verification not asked, so a security key without a PIN
answers) and `possessed!(credential, challenge, keys)` for the check.
A label is text, cut at 60 graphemes and 255 code points (one grapheme
may be many), never inside a grapheme, spaces and invisible marks at
either end dropped; none given, or nothing left, is none (nil), for
the page to name in its own language.

## Who is calling

```ruby
SESAM = Sesam::Settings.new(
    store: Sesam::SequelStore.new(db),  # or a callable yielding a store
    lan: ["192.0.2.0/24"], proxies: ["127.0.0.1"],
    api_keys: true, sign_in: %w[password passkey], cookie_path: "/app",
    session:, fresh_for: 600, passkey:, reserved: %w[root], app: "app",
    invitation: { sessions: :end, keys: :drop, passkeys: :drop,
                  password_on_passkey: :drop }
)
found = SESAM.access.caller_for(env)
found.verdict  # :credential, :lan or :refused
found.name     # "alice", "lan:192.0.2.9", "app:warm"
```

[examples/lan-and-keys](examples/lan-and-keys) runs a LAN and API
keys behind a proxy. It names the hosts it answers under, as every
deployment does: `set :host_authorization, permitted_hosts:
["app.example.org"]`, the deployment's own hosts in place of that
one. Outside development Sinatra permits every host unless told,
and `sesam.same_origin!` takes the request's `Host` for the
application's own ([Known shortfalls](#known-shortfalls)); a host
not listed, in `Host`, `X-Forwarded-Host` or `Forwarded`, is
refused (403) before any route or filter runs, from the LAN too.
The proxy the client reaches answers those hosts alone and replaces
the forwarded headers the client sent rather than pass them on
([The caller behind proxies](#the-caller-behind-proxies)).

The order `Access#caller_for` decides in:

```text
┌──────────────────────────────────┐
│ a Bearer key (api_keys true) or  │
│ a session cookie naming a user   │──► admitted as that user
└─────────────────┬────────────────┘
                  │ else
                  ▼
┌──────────────────────────────────┐
│ a LAN address that is no proxy   │──► admitted as lan:ADDR, or as
└─────────────────┬────────────────┘   the user known at that address
                  │ else
                  ▼
┌──────────────────────────────────┐
│ the env key APP.internal         │──► admitted as APP:NAME
└─────────────────┬────────────────┘
                  │ else
                  ▼
┌───────────────┐
│ refused (401) │
└───────────────┘
```

What a spent invitation does to the account it resets is said by
who issued it, each in a policy of its own: `invitation`, an
administrator's (`Users#invite`), wanted wherever `sign_in` names a
way in and refused where it names none, where one kept from before
then opens nothing; and `recovery`, a link asked for from the sign-in
screen (`POST /session/recover`), off where not given: a link mailed
while it was on then opens nothing, refused at each request and not
revoked: it opens again if recovery returns within its lasts (at most
a day), and while open it blocks a new ask. To revoke them, once
every process serves with recovery off and their outboxes have
drained, run `settings.with_users(&:revoke_recovery_links!)` (every
recovery link of the store, an administrator's invitation kept). Such
an invitation
or link is refused at its check, its challenge and, where the route
is on, its spend, as a token that opens nothing is (404
`invitation_closed`, a failed lookup), before any proof guarding it
is asked. Each is a Hash of Symbols
naming every field the rest of the settings can answer, and no
other: there are no defaults, so that what an account loses is
always written where it is decided.

```ruby
invitation: { sessions: :end, keys: :drop, passkeys: :drop,
              totp: :drop, password_on_passkey: :drop },
recovery: { lasts: 3600, sessions: :end, keys: :drop,
            password_on_passkey: :keep }
```

- `sessions`, `:end` or `:keep`: whether the user's other sessions
  end; always said.
- `keys`, `:drop` or `:keep`: their API keys, said where `api_keys`
  is true. A key that leaked stops working with the account
  recovered.
- `passkeys`, `:drop` or `:keep`: their passkeys, said where a
  `passkey:` is given, and never by `recovery` where `second` names
  `passkey`: a passkey asked second is a second factor, which the
  mailbox must not take off. An administrator's invitation that
  keeps them keeps a thief's too, which would undo the reset: the
  suggestion above drops them, every device registering again.
- `totp`, `:drop` or `:keep`: their authenticator app, said by
  `invitation` alone, where a list names `totp`. `recovery` has no
  such field: a recovery link never drops a second factor. Dropped,
  a lost phone works no more and the account signs in with its
  password alone until its user sets up their app again; kept, a
  user who lost their phone needs an administrator to remove it
  (`Sesam::Totps#remove`).
- `password_on_passkey`, `:drop` or `:keep`: the password an
  invitation spent on a passkey leaves, said where `sign_in` names
  both `password` and `passkey`. One spent on a password ends with
  that new password whatever it says, the resets running first.
  Dropped by an administrator's invitation, a password that leaked
  goes with the reset; kept by a recovery link, a user who only lost
  a device need not set one again, at the cost of a password that
  leaked still signing in after the link.
- `lasts`, `recovery` alone: the seconds a link lasts, a whole
  number from 1 to 86400, a day, the longest any token lasts: a
  link left open blocks every new ask for its life.

`recovery` wants a session, `sign_in` naming a way in, and
`invitation`: where a link cannot reach, an administrator's
invitation is the way back. A Hash missing a field the settings
answer, holding one they do not (or a field of neither), or a value
outside its own, is refused, the error naming the issuer and the
field (`invitation: keys: missing`).

An invitation whose policy keeps the user's app (a recovery link's
always, an administrator's where `totp` is `:keep`) is spent
only with a code of that app in the same body (`totp`), at
`POST /session/invite` and `POST /session/invite/passkey` alike,
checked and spent as a second step's: none given, 403
`confirmation_required` (`by: "totp"`); a wrong one, 403
`second_refused`, the invitation still open. Wrong ones are counted
by the invitation (`second_by_try`) and by address, not by the
user's name: the fifth withdraws the invitation (404
`invitation_closed` after), and the owner's own sign-in is not
locked by them. The mailbox alone then sets no way in that signs in
past the app. A mailed code is not asked (the mailbox again).

Where `second` names `passkey`, a recovery link asks a user holding a
passkey (a security key included) an assertion of it too: spent on a
password, it takes every kind held in one body, the assertion in
`key`, over the challenge `POST /session/invite/key/challenge`
(`{ token }`) answers, the user's credential ids offered and
possession enough, as at a second step (403 `passkey_none` where the
link asks none). Its challenge and its field are its own, apart from
a passkey the spend registers (`credential`). None given, 403
`confirmation_required` (`by: "passkey totp"` where both are held,
`field: "key"`); a wrong one, 403 `second_refused`, counted as a
wrong code is, its challenge spent. Nor does a recovery link add a
passkey beside one held: `POST /session/invite/challenge` and
`POST /session/invite/passkey` answer 403 `recovery_passkey_held`,
the link still open for a password, since a passkey signs in alone,
past the password and the key. A recovery link there never replaces a
lost passkey: an administrator's invitation does. A user holding none
is asked none, and may still spend the link on a passkey.

What a user holds of a kind the settings no longer declare (an app
where no list names `totp`, passkeys with no `passkey:` given, API
keys with `api_keys` false) an administrator's invitation drops, so
that it does not come back once the kind is declared again. A recovery
link is refused while its user holds an app it cannot ask (403
`recovery_unavailable`, `by: "totp"`, at the check and at the spend,
the link still open): the mailbox alone never takes it off, and an
administrator's invitation is the way.

`fresh_for` (seconds, no default: given wherever a session is, and
refused without one) is how recent a user's own proof
must be where there is nothing else to give: setting
a first password, a passkey added and any other sensitive change
(`sesam.confirm!`) by a user who can give no kind a list names (one
the application signed in itself, `sesam.sign_in`, or one whose
password `Users#unpassword!` took while their sessions stayed; a
security key is neither), and what the application asks
`sesam.fresh!` for. A recent sign-in confirms only such a user: where
`confirm_only` names `code`, which anyone can be sent, it confirms no
one, and `GET /session` says `["code"]` in `confirm`. It
may equal the session's `lifetime`, which counts every live session
of the user's own as fresh.

Four settings say what a caller may present or be asked, each as
given and none worked out from the objects given. `api_keys` (false
by default): whether a Bearer key is a way in. `sign_in` (none by
default): the kinds a browser signs in with, among `password` and
`passkey`, in the order a sign-in screen offers them. `second`
(none): the kinds that may be asked after a first proof, among
`passkey`, `totp` and `code`, in the order given, where the
application says (`second_by`, below). `confirm_only` (none):
kinds among `passkey`, `totp` and `code` that confirm a change and
neither sign in nor are asked second. Whatever any of the three
lists names confirms a change, and nothing takes a kind out of that
set. A passkey that `sign_in` does not name registers but signs no
one in (`POST /session/challenge` is 404) and spends no invitation;
`passkey` wants `passkey:`; `totp`, an authenticator app, wants
`totp:` (a `Sesam::Totp.new(secret, issuer:)`, its secret 32 bytes
or more kept as a session's is, and its own: the apps' secrets are
sealed under it, and rotating a session's secret leaves them be);
`code`, a code the application sends (`send_code`), is asked
only where the application names it. A list naming anything wants
a session, and `passkey` in `second` wants `password` in `sign_in`:
a passkey asked second is asked only after a password. What a spent
invitation does to an app is its policy's `totp` (above).
[examples/totp](examples/totp) runs an
app set up, confirmed, and asked at sign-in.

A sign-in can ask a second proof after the first, where the
application says (`second_by`, below): by default, after a
password, any kind in `second` that the user can give (a passkey
they registered). The first then answers 202, `{ name, second,
pending }`,
and no session: `second` the kinds any one of which completes it,
`pending` a token lasting ten minutes (`Tokens::PURPOSES`, `second`),
ended with the user's sessions. `POST /session/second/challenge`
`{ pending }` answers a passkey's options, offering the user's own
credentials;
`POST /session/second` `{ pending, credential }` (or `totp`, the
app's code, or `code` with `sent`, a mailed one's token from `POST
/session/second/code` `{ pending }`) gives the session,
its `how` the pair (`password+passkey`), and spends the token, the
token and the second proof spent in one transaction: of two
completions at once, the one finding the token spent is 404
`pending_closed` and spends nothing of its proof. A body
giving none of `second` is 403 `confirmation_required` (`by`: the
kinds), not counted; a wrong one 403 `second_refused`, counted by name
and address (5) and by name (5), which a password does not lift. Where
the application asks what the user cannot give, 403
`second_unavailable`: an invitation is the way back.

A setting not in `Settings::DEFAULTS` is refused, as are networks that
do not parse, a non-empty `lan` without `proxies` given (`[]` says
none: a proxy on the LAN left out would pass every caller it forwards
as itself, a LAN caller), a passkey without a session, a `store`
that is neither a store nor a callable yielding one (a database given
bare among them; a callable is entered once at a time by a
confirmation, which reads everything it checks in the one store it
yields), an `app` that is
not ASCII letters, digits and `-` from a letter (it names a header, a
realm and an env key), `api_keys` neither true nor false, a role
list that is not an Array of Strings (a bare String among them),
that names a kind twice or one that cannot play its role (`totp` in
`sign_in`, `password` in `second` or `confirm_only`, `fresh` or `key`
anywhere), a kind in `confirm_only` that another list names, a list
naming anything with no session, `second` or `confirm_only` naming
anything with `sign_in` empty, `second` naming `passkey` alone where
`sign_in` does too (a second proof is never the first again),
`api_keys` false with `sign_in` and `lan` empty (nobody is ever
admitted), a list naming `passkey` with no `passkey` given (nothing
the sign-in header advertises answers 404), `reserved` that is not
an Array of Strings, a `cookie_path` not a path from `/` of a URI
path's characters but `;` and `,` (Rack writes it into Set-Cookie as
given), or holding a `.` or `..` segment (which no browser asks for:
`Session`'s cookies refuse the same path, an ArgumentError), a
passkey given that no list names or that is not a
`Sesam::Passkey`, a `session` not a `Sesam::Session`, a
`throttle` or `recovery_daily` not answering `attempt!`, `release!`,
`retry_in`, `clear!` and `clear_prefix!`, a `throttle` without a
`window` of ten minutes at the least where a list names `code` (a
mailed code's life, so its guesses are counted while it lives), a
`totp` given where no list names `totp`, or none (no
`Sesam::Totp`) where one does, `fresh_for` missing where a session
is given, given where none is, not a whole number of
seconds more than 0 or past the session's `lifetime` (no proof
is older than its session), `invitation` or `recovery` not as said
above, and `passkey` in `second` with no `password` in `sign_in`. The
caller is, in order:
the user a Bearer key or a session names (a key only where `api_keys`
is true, a query string never); a LAN caller, named for the user
known at that address if any (a name, not a proof); a request carrying
`app.internal` in its env, which no HTTP request can set; else
refused. Behind `proxies` the caller is the rightmost Forwarded hop
that is no proxy, each proxy listed writing Forwarded itself, never
passing the client's on ([The caller behind
proxies](#the-caller-behind-proxies)); X-Forwarded-For alone never
admits, and is read only to check Forwarded: from a trusted proxy,
naming another caller or none it is a conflict, which withholds the
LAN and refuses what counts an address (400 `forwarded_conflict`),
and from a LAN peer no proxy either header withholds the LAN. An IPv4 address a
dual-stack socket reports as `::ffff:a.b.c.d` is that IPv4 address,
for the networks, the throttle and a user's LAN addresses alike
(`Users#address!` keeps it as the IPv4), and so is an entry of
`lan` or `proxies` written so (`::ffff:192.0.2.0/120` is
`192.0.2.0/24`). An IPv6 network holding every such address
(`::/0`) is refused: it would match no IPv4 peer. The Bearer scheme
is read whatever its case.

## The routes

sesam's routes and its gate stand in front of an application through
one of three fronts, each a require of its own over the shared layer
(`sesam/web`, Rack alone): Sinatra's (`sesam/web/sinatra_extension`,
`Sesam::Web::SinatraExtension`), bare Rack's
(`sesam/web/rack_middleware`, `Sesam::Web::RackMiddleware`) and
Roda's (`sesam/web/roda_plugin`, `Sesam::Web::RodaPlugin`). Each is
given the same three objects, `settings:`, `hooks:` and `replies:`
(below), makes of them one `Sesam::Web::Endpoint`, checked at boot,
and hands the application the request's `Sesam::Web::Api`: `sesam`
in a Sinatra route, `env["sesam.api"]` in a Rack application,
`r.sesam` in a Roda tree. examples/minimal, examples/rack and
examples/roda run the same sign-in on each, the other examples on
Sinatra; one suite (test/front_contract.rb) asks the same answers of
all three.

On Sinatra, a password sign-in and a route for a user alone, run
whole in [examples/minimal](examples/minimal):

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

`require "sesam/web"` is the shared layer, which needs Rack alone;
`sesam/web/sinatra_extension` is its front for Sinatra, and requires
`sinatra` itself. config.ru runs the application through
`Sesam::Web::SinatraExtension.bind(App, settings:, hooks:,
replies:)`, its last line: `settings:` the `Sesam::Settings`,
`hooks:` the application's hooks (a `Sesam::Web::Hooks`, below;
sesam's own by default), `replies:` how answers render (a
`Sesam::Web::Replies`; sesam's JSON by default). It makes of them a
`Sesam::Web::Endpoint`, whose constructor checks them all at boot
(the hooks as said below) and freezes them, checks the class, and
publishes the Endpoint on that class alone; it returns the
application itself. Anything it refuses raises
`Sesam::Web::BindError` there, a `Sesam::Error`, saying so, and
leaves the class unbound: bound again, a class is checked anew, its
Endpoint taken away first, before its arguments (an unknown keyword,
or no `settings:`, an ArgumentError). A class never bound, a subclass of a bound
one among them, serves none of sesam's routes nor its helper: each
raises `Sesam::Web::BindError` (a 500). `hosts` are the hosts it
answers under (examples/minimal takes APP_URL's), named as every
deployment names them: outside development Sinatra permits every host
unless told ([Who is calling](#who-is-calling)).

A request for one of sesam's routes is the Endpoint's; every other is
gated before the application, always (`same_origin!`, then
`admit!`), by the middleware registering mounts, before any filter,
route or `public/` file of the application's: a refusal there is
sesam's answer whole, and nothing of the class runs. The application
writes no gate of its own, and nothing in it is open to all: a page
that must answer a caller not signed in (a recovery link's landing
page) is another application, mounted beside it in config.ru with
`map`, which sesam does not gate:

```ruby
map("/welcome") { run WelcomePage }
run Sesam::Web::SinatraExtension.bind(MinimalApp, settings:)
```

Sinatra's own protections stay as Sinatra sets them, but one, which
every example turns off (`set :protection, except: :json_csrf`):
JsonCsrf answers a JSON reply to a cross-site request carrying no
Origin with a text/plain `403 Forbidden`, in place of what sesam
said, its own 403 `cross_origin` among them. `sesam.same_origin!`
refuses a cross-site write already (below). sesam does not change
Sinatra's defaults itself.

On bare Rack, examples/rack runs the same sign-in in front of a Rack
application of its own, from its config.ru:

```ruby
require "sesam/web/rack_middleware"

use(Sesam::Web::RackMiddleware, settings:)
run RackExampleApp.new
```

`use(Sesam::Web::RackMiddleware, settings:, hooks:, replies:)` makes
the Endpoint as the stack is built, so that a configuration sesam
cannot serve stops the boot (`Sesam::Web::BindError`). The
parentheses are needed: Ruby reads a `settings:` ending a line
without them as taking the next line for its value, so `use
Sesam::Web::RackMiddleware, settings:` above `run App` would pass
what `run App` returns as the settings. A request for one of sesam's
routes is the Endpoint's; every other is gated before the
application, always (`same_origin!`, then `admit!`), then the
application called with the request's Api in `env["sesam.api"]`
(`Sesam::Web::RackMiddleware::API`), what that Api wrote added to the
application's answer. Nothing behind the middleware is open to all:
a part that must answer a caller not signed in is mounted outside it,
by a middleware before it in the stack, or in a `map` branch of its
own beside the one that uses sesam. A `map` beside a `use` at the top
of one `Rack::Builder` is not outside: every `map` there sits behind
every `use`, so such a page is gated, and refused to a caller not
signed in. The `use` goes inside its own branch:

```ruby
map("/welcome") { run WelcomePage }
map("/") do
    use(Sesam::Web::RackMiddleware, settings:)
    run App.new
end
```

Rack checks no host: examples/rack puts
`Rack::Protection::HostAuthorization` in front of sesam.

On Roda, examples/roda loads the plugin from its config.ru, on a
class of its own, before that class is frozen:

```ruby
require "sesam/web/roda_plugin"

app = Class.new(RodaExampleApp)
app.plugin(Sesam::Web::RodaPlugin, settings:)
run app.freeze
```

`plugin Sesam::Web::RodaPlugin, settings:, hooks:, replies:` is
loaded before the class is frozen (a frozen class takes no plugin,
and freezing one never configured raises `Sesam::Web::BindError`),
and makes the Endpoint then, published on that class alone: a
subclass serves nothing until configured anew. The plugin wraps the
main route: a request for one of sesam's routes is answered before
the routing tree or any before hook runs, and every other is
admitted first, so that the whole tree is gated and no route of it
can forget the gate. The tree reaches the request's Api as
`r.sesam`, which a method of the application's of that name may not
shadow (`Sesam::Web::BindError`). An instance `call` of the class's
or of a plugin's, which Roda dispatches by its old API around the
gate, is refused alike, when the class is configured, frozen or its
rack app built; and a class not configured (a subclass, or one whose
configuration was refused) answers no request, before any plugin of
its own runs. A route that must answer a caller
not signed in (a recovery link's landing page) is another
application, mounted beside it in config.ru with `map`, which sesam
does not gate:

```ruby
map("/welcome") { run WelcomePage }
run App.freeze
```

Roda checks no host either: examples/roda puts
`Rack::Protection::HostAuthorization` in front of it.

What the application calls of sesam is the request's
`Sesam::Web::Api`, which a Sinatra route reaches as `sesam`, the one
helper registering adds, a Rack application as `env["sesam.api"]`
and a Roda tree as `r.sesam` (named `sesam` below): `sesam.admit!`,
`sesam.same_origin!`,
`sesam.open?`, `sesam.who`, `sesam.caller`, `sesam.sign_in`,
`sesam.user!`, `sesam.fresh!`, `sesam.confirm!`, `sesam.link`,
`sesam.token`, `sesam.spend!`, `sesam.tell`, `sesam.refuse` (a
refusal by one of sesam's codes), `sesam.body` (the request's body,
read once), `sesam.answer` (an answer rendered as sesam's are) and
`sesam.settings` (the Endpoint's Settings). bind refuses an
application whose own `sesam` would shadow that helper, and one
keeping a method named `sesam_`, which no sesam calls: sesam's routes
are objects of sesam's own, and a method of the application's named
`answer` or `refusal` is its own.

A refusal is sesam's own `Sesam::Web::Refused`, raised, so that it
rolls back the transaction it crosses, and no framework's error
class: every front answers it as the Endpoint's renderer says, at
the refusal's own status, the answer sesam's whole
(`Cache-Control: no-store` with it), whether the gate raised it or
the application's own route did. On Sinatra it is answered before
Sinatra handles it as an exception (a 500, its exception page in
development), and no error block of the application's runs over it;
its answer, as what any request wrote of its own (a cookie a
`sesam.sign_in` set), is finished by sesam's middleware once every
after filter of the application's ran, so that none of them sets a
cache policy over its no-store, and a write one of them makes
reaches the answer. On Roda it is answered before `error_handler`
sees it, raised in the tree, in an after hook or in a
`class_level_routing` route alike, and the after hooks, which still
run on it as on the answer of a sesam route, change nothing of
either: sesam's answer reaches the client as sesam made it. What a
request wrote of the application's own answer (a cookie a
`r.sesam.sign_in` set, a status, a header) is written over it once
every after hook ran, so that no hook drops it, and a write an after
hook makes through `r.sesam` reaches the answer too. Any other
exception raised in one of sesam's routes is not sesam's to answer.
On Sinatra and
bare Rack it leaves sesam's middleware, past every error block of
the application's, to what stands outside it: the server's 500, or
Sinatra's exception page in development. On Roda, whose plugin wraps
`_roda_run_main_route` inside `error_handler`'s
`_roda_handle_main_route`, the application's `error_handler` sees
it. An exception the application's own route raises, other than a
refusal, takes every write of the request with it in every front: a
route that called `sesam.sign_in` before it raised answers its 500
with no session cookie, Sinatra's own 500 included.

sesam's own routes are mounted in front of the application, Rack
middleware registering adds with Sinatra's `use`
(`Sesam::Web::SinatraExtension::Mounted`): the Endpoint answers them
(`Sesam::Web::Endpoint#call`), and a request for one reaches no
filter, route nor error block of the application's. They run the
gate themselves: `sesam.same_origin!`, then `sesam.admit!` unless the
route is open to all (signing in, an invitation, a link, recovery,
signing out; `sesam.open?` says which). Their paths match exactly, a
trailing slash being another path whatever `strict_paths` says, and a
HEAD is answered as its GET with no body. An application's own route
on one of sesam's verbs and paths is never reached; `sesam.open?`
tells a request by its verb and path alone, so that on the
application's own paths, all gated, it is false.

`sesam.same_origin!` refuses (403) a write a browser makes for a
page of
another origin, on every route, open or not: a page elsewhere must not
drive a LAN browser into acting, nor sign it in as someone else. Over
https the browser says so in `Sec-Fetch-Site`, and only `same-origin`
and `none` pass (`same-site` is a sibling application, not this one).
Over plain http it sends no `Sec-Fetch-Site`, and its `Origin` must
be the request's own, scheme, host and port together (another port of
the same host is another application): its `Host`, or the host a proxy
says it forwarded (`Forwarded` or `X-Forwarded-Host`), each at the
scheme the request came by (a proxy ending TLS says `https`), or the
passkeys' origin exactly; `null` does not pass. A proxy must therefore
pass on the port the browser used, inside the name (`Host`,
`X-Forwarded-Host` or `Forwarded: host=`): nginx's `$host` drops it,
`$http_host` keeps it, and a port sent apart in `X-Forwarded-Port` is
not read.
No page can set either header, and a program sends neither and
passes. This holds for the application's own routes too, HTML forms
among them, so a LAN-trusting application needs no form token of its
own against current browsers. A `Rack::MethodOverride` in front of
sesam (Sinatra's `method_override`) turns a POST carrying `_method`
into the method it names before sesam sees it: one turned into a GET
(or HEAD, OPTIONS) passes, and reaches only what a cross-site GET
reaches, the GET route; one turned into PUT, PATCH or DELETE is
checked as that write is. `sesam.admit!` refuses an unknown
caller
with a 401, `WWW-Authenticate: Bearer realm="app"` and
`X-App-Sign-In` listing the browser's ways in
(`password passkey`, empty for none, with `recover` where a link may
be asked for). A user removed while one of sesam's routes runs for
them is answered so too, never a 500: the same 401 where the caller's
own user is gone, 404 `invitation_closed` where the route reads or
spends an invitation, 404 `pending_closed` for a sign-in waiting for
its second proof, and a first proof's 403 for a wrong credential
(`sign_in_refused`, `passkey_refused`) where it signs them in. What
an application's own hook raises (`second_by`) is its own, a
`Users::Error` among them, and is raised as before.
`sesam.who` is the caller's name, a label for an audit:
it names a LAN caller known at an address (`Users#address!`) by that
user's name, without any proof, so a rule of who may asks
`sesam.user!` instead. `sesam.caller` is the
caller whole (`Access::Caller`): `how` it came (`key`, a session's
`how`, `lan`, `app`; never nil for a caller admitted), `by` whom for
a marked session, and the session's `issued` moment, for an
application's own rules (a change of a way in asks `sesam.confirm!`).
`sesam.sign_in(name, how:, by: nil)` gives the browser a session; an
application giving one on a user's behalf marks it (`how: "as"` or
`"link"`). The session is the user's that `name` finds, under the
spelling kept ("ALICE" signs in alice); a name nobody holds raises
`Users::Error` (`user_unknown`).

To sign in as someone (an administrator seeing what a user sees), the
application's own route, behind its own rule of who may, gives a
marked session and writes its own audit line; the user's own sessions
are left alone, and `DELETE /session` ends it. Its guard asks the
administrator's own proof, given just now (`sesam.fresh!`), not any
session or key of theirs, since what it gives is a way into another's
account; the name, the caller's to write, goes into the audit line
quoted (`inspect`), so that a line break in it writes no line of its
own:

```ruby
post("/admin/as/:name") do
    halt 403 unless admin?(sesam.fresh!) # the application's rule
    audit("#{sesam.who} as #{params["name"].inspect}")
    sesam.sign_in(params["name"], how: "as", by: sesam.who)
    sesam.answer({ name: params["name"] })
end
```

The page reads `how` and `by` from `GET /session` to say so. The
administrator's own session is replaced in that browser: they sign in
again after, or act from a private window.

A one-shot link signs its user in once, for a guest who should not
have to invent a password, or a device the administrator hands over:
the application's own code makes it
(`sesam.link(name, by: sesam.who)`, a
token, `Users::Error` for no such user), never a route of sesam's and
never recovery, and carries it after the `#` of a link to its page,
which posts it to `POST /session/link`. Spent, it gives a session
marked `link`, by whom, and tells the application
(`notify(name, :link_spent)`). It lasts 15 minutes
(`Tokens::PURPOSES`, `link`), is spent once, and is withdrawn when the
user's sessions are ended, or what was given on their behalf. What is
spent is kept in the store until it lapses and a skew past it, so
neither another process (its clock a little behind) nor a restart
opens it again. A token carries the moment it was issued: one issued
more than the skew ahead of a process's clock is refused by it, as a
session cookie is at the gate (it would stay fresh for as long), and
so is one lasting past its issue and its purpose's longest, or one
carrying no issue time. A spend judges a lapse at the moment its
transaction holds the store, not before it waited for it.

```ruby
post("/admin/link/:name") do
    halt 403 unless admin?(sesam.fresh!) # the application's rule
    token = sesam.link(params["name"])
    sesam.answer({ link: "https://app.example.org/welcome##{token}" })
end
```

A token of the application's own purpose confirms what the
application keeps itself, a user's new mail address above all: an
address is a way in, since a link mailed to it resets the password,
so a change of it is confirmed as a password change is, and a link
mailed to the new address before it counts. sesam keeps no address
and sends no mail; it gives the pieces:

- `sesam.confirm!(body, by: nil, within: seconds, kind: nil)`: the
  caller's name, confirmed as a password change and a passkey's are,
  by any one of the proofs `by` names (`confirm_by` unless
  told), among those they can give: `password` (theirs, where
  `sign_in` names it), `passkey` (an assertion of theirs, where a
  list names it, and one of theirs is
  a passkey: a security key, registered `discoverable: false`, is not
  asked), `totp` (their app's code), `code` (a
  code sent, from `POST /session/confirm/code`, given with its `sent`
  token), `fresh`
  (their own sign-in within `within` seconds; a key gives no moment),
  this one only for a user who can give none of the others: where a
  password, a passkey, an app or a code can be, `fresh` is nothing
  they can give, whatever `by` or `confirm_by` names.
  A kind in `by` that no list names, and no `fresh`, raises
  `Sesam::Error`.
  `body` is the request's (a Hash: a `TypeError` else), read under
  sesam's names: `current` for the password, `totp` for the code,
  `credential` for the assertion (its options from
  `POST /session/confirm/challenge`, offering the user's passkeys and
  never a security key, the authenticator verifying its user; 404
  `passkey_off` there where no `passkey` is given, 403
  `passkey_none` to a user with no passkey able to confirm: a
  security key cannot).
  The first named that `body` holds is checked. A wrong password is 403
  `current_password_refused`, counted as a failed sign-in, by the same
  keys: five wrong ones lock that name's password sign-in from that
  address, even to the right one, until the window passes, and a right
  one before that clears the count (never a second step's); a wrong
  assertion 403 `passkey_refused`, its ceremony spent, the change
  rolled back or not, so that its cookie cannot try again, counted by
  name and address (not by name alone: any session or key reaches a
  confirmation). Either is counted by the
  caller's credential too, a session by its moment and a key as one:
  five wrong a window for each kind of proof, whatever addresses they
  come from, and the credential confirms no more by that kind until
  the window passes (by another kind it still may); the owner's
  other sessions go on. None held: `fresh`
  where named, else 403 `confirmation_required` (value `by`, the kinds
  space-joined; field `current` where the password is the one asked,
  `credential` where the passkey is), never
  counted. The LAN is refused (403 `user_required`), as is a marked
  session (403 `proof_required`), and a caller nothing can confirm;
  asked for nothing the caller can give (a `fresh` withheld among
  them), 403 `confirmation_unavailable`, with no `by`.
  `GET /session` tells the page what it takes, in `confirm`, in order:
  `["password"]` (send `current`), `["passkey"]` (send `credential`),
  `["password", "passkey"]` (either), `["fresh"]` (signed in within
  `fresh_for`, else sign in again: only for a user who can give no
  kind a list names; where `confirm_only` names `code`, it is
  `["code"]` for them instead), or
  `[]` (nothing can).
  `kind:` (a Symbol, the application's own: `:email_asked`) is
  what `confirm_by` is told, so that a change of its own may ask
  a stronger proof; with no block, that is all it does, there being
  no change to tell, and given with a `by:` naming proofs (not false
  or nil) it raises `ArgumentError`, `confirm_by` being then
  not asked. With a block, it makes
  the change one of sesam's kind (below): it always also withdraws
  the user's recovery links and tells a notice, so it is for a change
  bearing on a way in or on the account. A change that is neither
  confirms by `by:`, or by the form without a block before the
  application's own write. Every change of the block form, with a
  kind or without, renews the user's ways generation, which
  closes a second step, a ceremony or an enrolment they have pending.
  One of sesam's own (`:password_set`,
  `:passkey_added`, `:passkey_removed`, `:totp_added`,
  `:totp_removed`, `:sessions_ended`, `:link_spent`: the list is
  `Sesam::Web::Change::KINDS`) or one that is no Symbol raises
  `ArgumentError`: the application's change never passes as one of
  sesam's. A kind sesam adds later is therefore a breaking change for
  an application that uses it as its own kind, which then raises,
  and the release notes name it so.
- `sesam.confirm!(body, by:, within:, kind:) { |name, store| ... }`:
  the same, the block the application's change, run in the
  confirmation's transaction in `store`, which the user's change of a
  way in is too: the user's ways generation renewed first, then the
  proof checked and spent, then the block, then `changed`; the
  name is answered. Given a `kind`, the block is a change of it as
  sesam's are: `changed` sees it, the user's recovery links are
  withdrawn with it, and `notify(name, kind, **data)` is told
  once it is kept, `data` what the block told (`sesam.tell`); without
  one, none of these. A block may remove the user
  (`Users#remove`, which takes their links with them): the change is
  answered and told alike. A proof refused runs no block,
  and a refusal in the block keeps neither the change nor the proof
  spent, nor tells anything. Where the
  user's account moved after the caller's credential was checked
  (another change kept meanwhile, their sessions ended, the account
  removed and added again), 409 `change_conflict` and nothing kept:
  of two changes of one user at once, one is kept, and a session
  never confirms against an account it did not prove. Without a
  block, the confirmation is refused alike. A second change in the
  same request is guarded against what the first left: the request
  holds the caller's generations as read back from their row once the
  first is kept, whatever its block renewed (`Users#password!`). A
  first that ended the caller's own sessions (`end_sessions!`), or
  removed them, ended the credential the request came by: the caller
  is then who the gate finds without it, so a second change answers 401
  `sign_in_required`, or 403 `user_required` on the LAN.
- `sesam.user!`: the caller's user name by a credential of their own,
  a key or a session, for the application's rule of who may (an
  administrator's routes); 403 `user_required` for the LAN, a caller
  known at an address by a user's name among it, and 403
  `proof_required` for a marked session (someone acting as them).
- `sesam.fresh!(within: seconds)`: the caller's name, by their own
  recent proof alone (no LAN, no marked session) given at most that
  long ago (`fresh_for` unless said; a `within` that is not a whole
  number of seconds more than 0, or past the session's `lifetime`,
  raises `ArgumentError`, as it does for `sesam.confirm!`); 403
  `proof_required` else,
  which the page answers by asking them to sign in again. A key gives
  no moment, so it is never fresh. It is for freshness alone: a change
  of a way in asks `sesam.confirm!`, which asks a password of whoever
  has one.
- `sesam.token(purpose, name, data:, seconds: 3600)`: a token for the
  application's `purpose` (a word, no dot), naming a user and carrying
  `data` (any text), lasting at most a day (`Tokens::LONGEST`). One
  for the caller is bound to the generations their credential was
  checked with, and a confirmation held, never read again: their
  sessions ended between the two leave a token that opens nothing.
- `sesam.spend!(purpose, token, kind: nil) { |store, token| ... }`:
  the token spent once, as `Tokens::Token` (`user`, `data`,
  `expires`), and the block, where given, run with it in the spend's
  transaction: a refusal there undoes the spend, the token still
  open, and the application's change is kept only with it; 404
  `token_closed` for one used, lapsed, another purpose's, or withdrawn
  by the user's sessions ended (a password reset withdraws a change
  asked for before it) or by `Users#end_given!`.
  Failed spends are counted by address. `kind:` (a Symbol, the
  application's own, refused as `sesam.confirm!`'s `kind:` is; the
  token's `purpose` is the String it was made for) runs the spend and
  its block as a change of that kind for the token's user, as
  `sesam.confirm!`'s block is: `changed` sees it, the user's
  recovery links are withdrawn with it, and `notify(name,
  kind, **data)` is told once it is kept, `data` what the block
  told (`sesam.tell`). The change's `client` is whoever spends and
  its `proofs` are empty, the token being the authority: an audit
  row tells a change a token confirmed by its purpose. A token
  closed between its read and its spend (its user removed, or it
  spent meanwhile) is 404 `token_closed` there too, as without
  `kind:`. Like `sesam.confirm!`, it is then never called in a
  transaction the application opened.

`sesam.confirm!` (and `sesam.spend!` given `kind:`) changes the store,
and never in a transaction the application opened: called inside one it
raises `Sesam::Error` and keeps nothing, since what a refused proof
spends alone (a passkey's ceremony) would be undone by its rollback. The
application's work that belongs with it goes in its block, which runs in
sesam's own transaction. `sesam.spend!` without `kind:` and
`sesam.sign_in` run inside one: the spend is kept or undone with it, and
the session cookie is set only once it is kept. In the example below the
address asked and its revision are kept in the confirmation's
transaction, a change of `:email_asked`, which withdraws the recovery
links open then, the address being what recovery mails to, and tells
the address it would replace (`sesam.tell(current:)`), which
`notify` mails once the change is kept: its owner is warned of
an ask while the link is still unspent, should someone else have made
it. The token is made and mailed only once that is kept: a
confirmation refused or rolled back mails and tells nothing. The token
carries the revision; the spend's block sets the address only where that
revision is still the newest asked, the update's count of rows saying
so, so that an older link, still open, is refused (409) and stays
unspent, even where a newer one is asked while it is spent. The spend is
a change of `:email_changed`, named for what it does: it withdraws the
user's recovery links asked since, mailed to the address being replaced,
so that they open nothing after it, and it tells the address replaced
(`sesam.tell(previous: old)`), which `notify` mails once the
change is kept, on the outbox: a mail failing fails no answer over a
change kept, and each notice carries the address its own change
replaced, however late the outbox runs it. The example prints its mails,
as a deployment never does: the server's output is a log, and a link
printed there is a credential in it. The two routes and the hook, run
whole in [examples/email-change](examples/email-change):

```ruby
put("/me/email") do
    body = sesam.body
    address = body["email"].to_s
    mailable = URI::MailTo::EMAIL_REGEXP.match?(address) &&
               !address.match?(/[[:cntrl:]]/)  # no header written
    sesam.refuse(422, :change_refused, "email") unless mailable
    waited = sesam.settings.throttle.attempt!("email:#{sesam.who}", 3)
    sesam.refuse(429, :too_many_tries, seconds: waited) if waited
    revision = SecureRandom.hex(8)         # the newest asked wins
    name = sesam.confirm!(body,          # the confirm_by hook's
                          kind: :email_asked) do |user, store|
        row = store.db[:emails].where(user:)  # the application's table
        sesam.tell(current: row.get(:address))       # for the notice
        row.update(pending: revision, pending_address: address)
    end
    token = sesam.token("email", name, data: revision)  # once kept
    mail(address, "https://app.example.org/email##{token}")  # the app's
    status 202
end

post("/email/confirm") do
    address = nil
    sesam.spend!("email", sesam.body["token"],
                 kind: :email_changed) do |store, token|
        row = store.db[:emails].where(user: token.user)
        old = row.get(:address)                  # the address replaced
        set = row.where(pending: token.data)          # still the newest
                 .update(address: Sequel[:pending_address],
                         pending: nil, pending_address: nil)
        sesam.refuse(409, :change_conflict) unless set == 1
        sesam.tell(previous: old)                # for the notice
        address = row.get(:address)
    end
    sesam.answer({ email: address })
end

class EmailChangeHooks < Sesam::Web::Hooks   # bind's hooks:
    include EmailChangeMail                    # mail, the routes' too

    def notify(_ctx, _name, kind, **data)  # on the outbox, once kept
        case kind
        when :email_asked                # while the link is unspent
            to = data[:current]
            text = "a change of address was asked from your account"
        when :email_changed
            to = data[:previous]         # as this change replaced it
            text = "your address changed"
        end
        mail(to, text) if to                         # the notice
    end
end
```

An address is checked before anything is asked: one that is no mail
address, or holds a control character (a CR and LF would write a
header of the mail it is sent in), is 422 `change_refused` (`field`:
`email`). sesam counts wrong passwords given to `sesam.confirm!`;
asking for a change is the application's to throttle, since each ask
mails a link to an address the asker names: here three a window by
caller (`sesam.throttle`), 429 `too_many_tries` past them. Of the
`Users` calls an application makes behind its own routes, those that
give a way in want `sesam.confirm!` before them when a user asks for
themselves: a key minted for oneself (`Users#key`), as a new mail
address does. Ending one's sessions (`Users#end_sessions!`) wants it
too, as `DELETE /sessions` does: a stolen cookie alone must not sign
its owner out of every browser. An application's own route confirmed
by `sesam.confirm!` with a `kind:` of its own is told and closes
the recovery links as sesam's are; it still takes a key, which
`DELETE /sessions` refuses (refuse it with
`sesam.caller.how == "key"`).

- `GET /session`: who is calling: name, via, how and by (as
  `sesam.caller` says), the profile, password set, what confirming
  them takes (`confirm`), the passkeys' origin, the ways in
- `POST /session/password` (open): signs in by name and password, or
  answers 202 where a second proof follows
- `POST /session/second/challenge`, `POST /session/second` (open): the
  second proof, with the first's `pending` token
- `PUT /session/password`: changes one's password, confirmed as
  `sesam.confirm!` says (the `current` password, a passkey's
  `credential`, an app's `totp`, ...); other sessions end,
  and a browser's is given again, as it came.
  This, `DELETE /sessions`, the `/passkeys` writes and the `/totp`
  writes refuse a marked session (403, `proof_required`), which may
  list the passkeys, and a key (403, `session_required`): a way in is
  changed by a session, so that a key left in a script never moves
  the account's way back in. A LAN caller with no session is 403
  `user_required` there
- `DELETE /session` (open): signs out this browser only: a copy of
  its cookie stays valid until it lapses or the user's sessions are
  ended (`DELETE /sessions`, or `Users#end_sessions!`)
- `DELETE /sessions`: signs the user out everywhere, this browser
  included: every session of theirs ends (`Users#end_sessions!`) and
  this browser's cookie is dropped; 200 `{ name }`. A change,
  confirmed by its body as `sesam.confirm!` says (kind
  `:sessions_ended`, the same 403 codes as the other changes when
  the proof is missing or wrong), refused to a key (403,
  `session_required`), 401 without a session. As every change does,
  it also withdraws the user's recovery links and renews their ways
  generation, so a link mailed before, a second step, a ceremony or a
  mailed code pending closes. A browser on a trusted network keeps
  being admitted by its address once its cookie is dropped. The
  user's API keys stay: `Users#unkey` ends them. A session given by a
  one-shot link cannot do it (a marked session). Its confirmation is
  counted by the session, as every confirmation is: one who holds a
  copy of the cookie can make it answer 429 for a while, which the
  owner passes by signing in again and calling from the new session
- `POST /session/challenge`, `POST /session` (open): signs in by
  passkey, two calls; the authenticator must verify its user (asked
  `required`), or the answer is 403 `passkey_refused`. An answer
  altered in any field is that refusal too, never an error, whatever
  the webauthn gem raises on it (counted, its ceremony spent), as it
  is 422 `passkey_not_registered` wherever a passkey is registered;
  what sesam's own code raises meanwhile (the store's failure, a bug)
  is raised as it was
- `GET /passkeys`, `POST /passkeys/challenge`, `POST /passkeys`,
  `DELETE /passkeys/:id`: one's passkeys. Adding one is confirmed at
  the challenge, removing one on the DELETE, each by its body as
  `sesam.confirm!` says (the `current` password, a passkey's
  `credential`, ...); the answer to `POST /passkeys`
  counts only for a challenge this caller asked to register. A passkey
  not there is 404 `passkey_unknown` before the DELETE's confirmation,
  which then spends no proof. `discoverable: false` in the
  challenge's body registers a security key (not stored by the
  authenticator, offered by its id: a second
  factor, not a way in alone; 404 `security_key_off` where `second`
  names no passkey, before the confirmation is checked, since it
  would serve for nothing); `GET /passkeys` lists `discoverable`
- `POST /session/second/code` (open), `POST /session/confirm/code`: a
  code made and handed to `send_code`, 202 `{ sent }`, the token
  to give back with it: ten minutes, once, for its own purpose (a
  confirmation's signs no one in), closed for good after five wrong
  guesses (the last spends its token in the store, so neither the
  throttle's window passing nor a restart opens it again), three sent
  a name a window, a sign-in's and a confirmation's apart;
  it carries a keyed digest, never the
  code, and a sign-in's the keyed digest of its `pending` too: it
  completes that pending sign-in alone. 422 `code_not_sent` where the
  application could not send it
- `GET /totp`: whether one's app is set up; `POST /totp/secret`
  (confirmed): a new secret, `{ secret, uri, pending }`, shown once,
  nothing kept; `POST /totp` `{ pending, totp }`: kept once its first
  code is right (a wrong one leaves `pending` open; 409 `totp_enrolled`
  for a second app); `DELETE /totp` (confirmed by a code of the app
  itself, not the password, once an app is found: 404 `totp_none`
  first, no proof spent). A code serves once:
  its step is spent, at a sign-in and a confirmation alike
- `POST /session/invite/check` (open): whose invitation a token is,
  without spending it, and `second`, what its spend asks besides
  (`["passkey", "totp"]`, `["passkey"]`, `["totp"]`, or `[]`)
- `POST /session/invite` (open): spends it on a password, with an
  app's code (`totp`) and a passkey's assertion (`key`) where
  `second` says so; the user's other sessions end where the issuer's
  `sessions` says `:end`. The token is found open
  first, a lookup counted as the check's, and the password checked
  and hashed only then
- `POST /session/invite/key/challenge` (open, `{ token }`): the
  challenge `key` answers, the user's credential ids offered; 403
  `passkey_none` where the link asks no passkey
- `POST /session/invite/challenge`, `POST /session/invite/passkey`
  (open): spends it on a passkey; 403 `recovery_passkey_held` for a
  recovery link whose user holds a passkey `second` asks
- `POST /session/recover` (open): a link asked for by `who`, a login or
  what the application knows a user by; 202 whatever it names; 404 where
  `recovery` is off
- `POST /session/link` (open): spends a one-shot link (`token`) for a
  marked session; 404, `token_closed`, for one used, lapsed or withdrawn

An invitation's life:

```text
         ┌──────────────────────────────────────────┐
         │ an invitation made                       │
         │ (Users#invite, or POST /session/recover) │
         └─────────────────────┬────────────────────┘
                               │
                               ▼
              ┌────────────────┴────────────────┐
              │ the link, its token after the # │
              └────────────────┬────────────────┘
                               │
                               ▼
                ┌──────────────┴─────────────┐
                │ POST /session/invite/check │
                │ (read, not spent)          │
                └──────────────┬─────────────┘
                               │
            ┌──────────────────┴─────────────┐
            ▼                                ▼
┌───────────┴──────────┐    ┌────────────────┴────────────────┐
│ POST /session/invite │    │ /session/invite/challenge, then │
│                      │    │ /session/invite/passkey         │
│ spent on a password  │    │ spent on a passkey              │
└───────────┬──────────┘    └────────────────┬────────────────┘
            │                                │
            └──────────────────┬─────────────┴──► refused: stays open
                               │
                               ▼
         ┌─────────────────────┴────────────────────┐
         │ their other sessions end, their passkeys │
         │ app and API keys go, as the policy of    │
         │ the invitation's issuer says             │
         └─────────────────────┬────────────────────┘
                               │
                               ▼
           ┌───────────────────┴──────────────────┐
           │ the user signs in with what they set │
           └──────────────────────────────────────┘
```

A ceremony's challenge is a token of its kind (`ceremony.sign_in`,
`ceremony.register`, ...), bound to its user's sessions and ways,
and spent once in the store, so an answer sent again with its cookie
is refused, and a ceremony begun ends with its user's sessions or a
change of a way in kept meanwhile (a pending second step, a TOTP
enrolment and a mailed code too). A registration's
(`POST /passkeys`) is spent whatever the answer: one refused by
verification spends it too, and its cookie tries no more.
A credential id is registered once: a registration offering one
registered already, whoever holds it, is refused (422
`passkey_registered`; `Passkeys#add` raises `Passkeys::Taken`), its
record kept, never replaced by another public key and a counter from
zero. The counter an assertion moves is written only where the
record still holds the public key it was verified against. Whatever
refuses an invitation's password or passkey leaves the invitation
open.

A link asked for (`POST /session/recover`) is answered the same
whether or not it names anyone, and at once, by the same work: the
ask is delivered to the outbox, whose workers look the name up and
hand the link over after the answer, since a mail sent only for
someone who exists would otherwise show in the time it takes. It is
made only for a user the application can reach (`reachable?`),
so that an open invitation of someone else's is never withdrawn in
vain, and never while they hold one an administrator gave them,
which the link would withdraw, nor while a recovery link mailed them
is still open, which their mailbox holds (the answer the same,
nothing mailed); kept first, then handed over
(`send_invitation`, `true` once handed): a mail failing or
cut, or any other result, withdraws it, so that no link nobody
holds stands in the next one's way. An address
asks 20 times a window (429 after); a name is mailed 3 times a window
and 10 times a day (silently after), counted only when a link is
mailed: asks over an open link, and links withdrawn, count nothing,
so that however many ask, or however often the mail fails, a link
comes again once the one mailed lapses.
[examples/recovery](examples/recovery) runs it, its hooks printing
the mail. A deployment mails it, never prints it: the server's output
is a log, and a link printed there is a credential in it, a way into
the account for whoever reads the log.

Bodies are JSON (`name`, `password`, `current`, `token`, `credential`,
`label`, `discoverable`, `pending`, `totp`, `code`, `sent`, `who`).
Failed sign-ins are counted by name and address (5) and by address
(20), refused passkey sign-ins by address (20, before the answer is
checked, so one past the limit spends nothing), sign-in challenges
issued by address (60), failed invitation lookups by address (20), an
IPv6 address counted by its /64, over the Throttle's window. Each
limit here is a setting, these numbers unless given: `limits:` takes a
Hash over `Sesam::Settings::LIMITS`' keys (`sign_in_by_try`,
`sign_in_by_peer`, `passkey_by_peer`, `challenges_by_peer`,
`second_by_try`, `second_by_name`, `confirm_by_credential`,
`lookups_by_peer`, `code_guesses`, `codes_sent`, `recover_by_peer`,
`recover_by_name`, `recover_by_day`), each a whole number more than 0;
another key or value is refused when the Settings is made. Past
them, 429, saying in `Retry-After` and in `values.seconds` how long
until one more try is let through: the window at most, shrinking as
the failures lapse.

A proof of who the caller is forgets their name's failures: their
password matched (at sign-in, or as the current one in a change) or a
passkey of theirs, from that address; an invitation spent, from
every address, since it is often opened on another device (a one-shot
link spent forgets nothing). An
address's own count (20) is never forgotten: a reset does not lift
it. A kind no list names answers 404 on its routes; every passkey
route, the listing and the deletion among them, answers 404
`passkey_off` where no `passkey` is given, before anything else: a
registration's confirmation is then neither checked nor counted.

How sesam's answers and refusals render is declared, never taken
from a method's name: a front's `replies:`, an instance of a subclass of
`Sesam::Web::Replies` defining either or both of these, each given
the request's Context first (`ctx`, as a hook is: below) and
returning the media type and the body, two Strings; what it leaves
out is sesam's. sesam sets the status (the refusal's own on a
refusal) and every other header: a renderer writes neither. One that
is no Replies, a public method of another name, or one that cannot
take its two arguments is refused at boot by the Endpoint
(`Sesam::Web::BindError`), read off its parameters, never called; a
renderer returning anything but two Strings fails the request
(`Sesam::Error`):

- `answer(ctx, data)`: every answer; by default `application/json`,
  `{"data": …}`.
- `refusal(ctx, failed)`: what a `Refused` answers; by default
  `application/json`, `{"error", "field", "code", "values"}`, the
  English beside the code and values (`{}` for none); the one place
  to translate. Every refusal sesam makes raises its own
  `Sesam::Web::Refused` (`status`, `said`, a `Sesam::Message`, and
  `field`), whatever the application defines: rendering it is all an
  application changes, so no method of its own can let a refused
  caller through. A `Refused` carries a Message and nothing else
  (`TypeError`).

Every answer of a sesam route says `Cache-Control: no-store`, its
refusals (401, 403, 404, 409, 413, 415, 422, 429) included: what a
sign-in, a session or a secret answers is kept by no cache on the
way, nor the browser's. The Endpoint sets it last on its own answer,
which no filter of the application's changes, so a renderer of the
application's cannot drop it. A refusal of the application's own
route, by the gate (401, 403 `cross_origin`) or raised in it (403
`user_required`), is sesam's answer whole in every front, no-store
included; what the application's own routes answer keeps its own
cache policy.

The body is sesam's to read (`sesam.body`): the JSON object, parsed
once and kept in `request.env["sesam.body"]`, so that every later
call, the application's then sesam's, returns the same object; 415
for a body said to be anything but `application/json`, an empty one
too, and for one said to be nothing unless it is empty; 422 for one
that is no object. It is read at most 64 KiB (`Web::Body::MAX`): 413
`body_too_large` past it, a `Content-Length` saying more refused
before any read, and the read stopping there whatever it says. Every
string in it, key or value at any depth, is valid UTF-8 free of NUL,
else 422 `body_not_text`: what a route hands a regex or the store is
text.

The hooks are an object of the application's, given its front as
`hooks:`: an instance of a subclass of `Sesam::Web::Hooks`, built
with the application's own data (`MailHooks.new(emails:)`), shared by
every request and frozen by the Endpoint, so that it holds no
request's state. Each hook is a public method of it, given the
request's Context first (`ctx`: `ctx.request`, its Rack request;
`ctx.settings`, the Endpoint's Settings; `ctx.api`, the request's
Api); a helper of its own is private. A hook runs as the hooks
object, never as the application: no `settings`, helper nor `status`
of the application's there. What the subclass leaves out answers as
`Sesam::Web::Hooks` does:

```ruby
class MailHooks < Sesam::Web::Hooks
    def initialize(emails:)
        super()
        @emails = emails
    end

    def reachable?(_ctx, name) = @emails.key?(name)
end
```


- `changed(ctx, change, store)`: in the store's transaction where a
  user's way in changed or their sessions ended (or the block of
  `sesam.confirm!` ran, or that of `sesam.spend!` given `kind:`),
  handed the change (`Sesam::Web::Change`): its `name`, its `kind`
  (`:password_set`, `:passkey_added`, `:passkey_removed`,
  `:totp_added`, `:totp_removed`, `:sessions_ended`; for the
  application's own, the `kind:` `sesam.confirm!` or `sesam.spend!`
  was given, nil for none), the
  `proofs` that confirmed it (`kind`, `at`: for a passkey or an app
  added, the confirmation given at the first call, which its ceremony
  or pending token carries; for an invitation, the second proof it
  took, none where it asked none), their `how`, and the
  `client` (the caller, nil on a route open to all: an invitation),
  what an audit row records; on a SequelStore, `store.db` writes in
  it; by default nothing. A `store.rollback!` there
  refuses the change (409 `change_refused`): nothing kept, no session
  given, no `notify`, and an invitation it was spent on still
  open.
- `notify(ctx, name, kind, **data)`: after it, or after a one-shot
  link spent (`:link_spent`), one of sesam's own kinds (the list is
  `Sesam::Web::Change::KINDS`, as `sesam.confirm!` above gives it),
  and the application's own kind given to `sesam.confirm!`'s block
  or `sesam.spend!` as `kind:` (none where it gives none); by
  default nothing. `data` is what that block told by
  `sesam.tell(**data)`: called in the block of `sesam.confirm!` or
  `sesam.spend!`, either given `kind:`, it adds to what the change's
  notice carries, as the change left it (several
  calls merge, a later key winning), Symbol keys and plain values
  only (String, Integer, Symbol, nil, true, false; `TypeError` else),
  kept as a frozen copy; called anywhere else it raises
  `Sesam::Error`. sesam's own kinds tell no data; one of the
  application's own takes `**data` (the Endpoint refuses a notify
  taking no `**`), so that what a route tells never fails it on a
  worker. Told
  once the change is kept, off the request's thread, by the outbox
  (`settings.outbox`, a
  `Sesam::Outbox`). Recovery asks wait
  in a queue of their own, the notices and the rest in another, each
  with two workers and at most 100 events waiting, one more dropped
  and said by its kind (`sesam: outbox full, recover dropped`): a
  burst of recovery asks drops recovery asks, never a notice, which
  only a flood of kept changes could drop. An event running past
  `outbox_timeout` seconds (30 unless given) is ended, said as a
  failure of `Timeout::Error`, its worker free for the next. It is
  interrupted wherever it is (Ruby's `Timeout`), so a hook may be cut
  mid-way, a mail half-sent included: a hook that must not be bounds
  its own work under the timeout (its mailer's own timeouts). A
  failure there is said on the server's output by its class and an
  id (`sesam: notify failed: IOError (id 9f2c41d07a6b3e85)`), and the
  change, kept, is answered as made. `outbox.drain` waits for what
  was delivered (`drain(within: 5)` no longer than that): a test
  reads what it was told after it. At exit the process waits for
  what is queued, 5 seconds at most: what is still waiting then is
  lost, said by nothing.
- `second_by(ctx, name, first, usable)`: what a sign-in by `first`
  (`password`, `passkey`) asks besides, among `usable` (the kinds in
  `second` the user can give, `first` left out); it returns an Array,
  `[]` for none,
  which signs in at once (anything else raises `Sesam::Error`, as
  does a kind `second` does not name, beside others or not; one the
  user cannot give is dropped). By
  default, after a password, `usable` but a mailed code; after a
  passkey, nothing.
- `confirm_by(ctx, name, usable, kind)`: what confirms a change
  where `sesam.confirm!` is not told, among `usable`; `kind` the
  change's (`:password_set`, `:passkey_added`, `:passkey_removed`,
  `:totp_added`, `:totp_removed`, `:sessions_ended`; for the
  application's own, the `kind:` `sesam.confirm!` was given, `nil`
  for none). A kind no list names, and no `fresh`, raises
  `Sesam::Error`, beside others or not; one the user cannot give is
  dropped.
  By default, for `:totp_removed`, `totp` alone where it is usable
  (the password, which a guesser may hold, does not take the second
  proof off; a lost device is an administrator's invitation);
  otherwise all but a mailed code, and but `totp` where `password` is
  among them; `code` where it is all they can give (a code not sent,
  422 `code_not_sent`, never falls back to `fresh`); and `fresh` only
  where nothing else.
- `send_code(ctx, name, code, why)`: hands a code over (mailed, to
  the address the application keeps), `why` `:second` or `:confirm`;
  `true` once it is, and anything else is a code not sent (422
  `code_not_sent`). By default nil: no code is sent.
- `profile(ctx, name)`: merged into `GET /session` and the invitation
  check; by default `{}`. A key of sesam's own there (`name`, `via`,
  `how`, `password`…) raises `Sesam::Error` rather than replace it.
- `named(ctx, text)`: a link asked for: the user `text` names besides a
  login (an email address); by default `nil`.
- `reachable?(ctx, name)`: a link asked for: whether `name` can be
  handed one at all (an address known); false keeps no invitation;
  by default `false`.
- `recovery_asked(ctx, name, store)`: a link about to be handed to
  `name`, in the invitation's transaction in `store`; by default
  nothing. One it rolls back (`store.rollback!`) keeps no invitation,
  and nothing is handed over; one whose transaction fails after its
  commit (an `after_commit` of its raising) is withdrawn, never
  handed over.
- `send_invitation(ctx, name, token)`: hand the invitation over (mail
  it), once it is kept, and return `true`; by default nothing (`nil`).
  One returning anything but `true` (said on the server's output by
  the hook and the result's class), or not returning, raising or cut
  by the outbox (`outbox_timeout`), withdraws the invitation: a mail cut may have gone out, its link then no longer
  works and its user asks again, rather than wait out the open one.

These four run after the answer, on the outbox's workers: a
thread-local the application set for the request (who acts, for an
audit) is not there, so they take what they need from the request
itself: where it came from and how, never its body nor a credential
it bore. Each is given the Context of a request of its own, not the
route's: no caller admitted, no `params`, `rack.input` empty, a
`ctx.api` (`Web::OutboxApi`) that keeps `settings` and `open?` and
raises `Sesam::Error` for every operation reading the caller or
writing an answer (`admit!`, `who`, `sign_in`, `token`, `body`,
`answer`...), which would act on a copy of the env, and a Rack
request whose env holds only these keys of the request's
(`Web::Detached::KEPT`):
`REQUEST_METHOD`, `SCRIPT_NAME`, `PATH_INFO`, `QUERY_STRING`,
`SERVER_NAME`, `SERVER_PORT`, `HTTP_HOST`, `rack.url_scheme`,
`HTTPS`, `REMOTE_ADDR`, `HTTP_FORWARDED`, `HTTP_X_FORWARDED_FOR`,
`HTTP_X_FORWARDED_HOST`, `HTTP_X_FORWARDED_PROTO`,
`HTTP_X_FORWARDED_SSL`, `HTTP_X_FORWARDED_SCHEME`,
`HTTP_X_FORWARDED_PORT` (so that `ctx.request.url` builds the request's own
link behind a proxy), `HTTP_ACCEPT_LANGUAGE`, `HTTP_USER_AGENT`,
`rack.errors` and `rack.logger`. That URL is only as trusted as the
request's `Host`, which the asker writes: a link mailed to a user is
built from the application's configured base URL, never from the
request (examples/recovery's `APP_URL`). No `Authorization`
header, no cookie, no session: no password, key or cookie outlives
the answer in a queued event. What a hook needs of the body is
handed to it (recovery's `who`). `notify` is given such a
Context too. A failure of
`send_invitation` is said on the server's output by the
exception's class and a random id
(`sesam: no link for alice: IOError (id 9f2c41d07a6b3e85)`), never by
its message, which may hold an address or the link itself: the
application logs more in its own hooks. A test waits for them with
`settings.outbox.drain`.

The Endpoint checks the hooks against the settings, at boot, raising
`Sesam::Web::BindError` naming what it found; no hook is called
there. A hook is the application's own wherever its object finds it
below `Sesam::Web::Hooks` (its class, a module it includes, a class
between them, the object's singleton), as told by the method's
owner: sesam's defaults alone are not. Each hook is public, and each
of the application's own takes what sesam calls it with, the
Context then the positional arguments listed above, and no required
keyword (compared by the method's parameters, the hook never
called); its `notify` takes `**`. Any other public method of the
hooks object's is refused: a hook misspelt (`send_invite`) would
leave the default answering. So is a hooks object, or a Replies,
answering any public method of `Object`'s below `Object` (`freeze`,
`dup`, `clone`, `==`, `respond_to?`, `method`..., and one a gem gives
every object, as `to_json`): the checks call them and trust what
they say, and the Endpoint keeps the very object it was given,
frozen. Where the settings need one, the
application defines it: `recovery` needs `reachable?` and
`send_invitation` (`named` and `recovery_asked`
stay optional), `code` in any list needs `send_code`, and
`code` in `second` needs `second_by` too, whose default never
asks a code, as does any `second` where `sign_in` names no password:
the default asks nothing after a passkey, so that `second` would be
asked of nobody. `confirm_by` is never needed: a page asks a code
by `sesam.confirm!(body, by: %w[code])`. A hook its settings would
never call is refused as well: the four recovery hooks without
`recovery`, `send_code` with no `code` in any list, and
`second_by` with `second` empty.

## What sesam says

Every refusal a person may read is a code of `Sesam::MESSAGES`, with
its English there and its values named (`%{shortest}`): a
`Sesam::Message`, `code` and `values`, its `to_s` the English. The
routes answer the code and values beside the English, and hand the
application's `refusal` the Message itself, so a page in another
language translates by code and places the values where its own words
want them; it never matches on the English, which may be reworded. A
`Users::Error` carries one too (`said`), for what an administrator
names (a user, a key, an address) and the rules of a new password.

```ruby
said = Sesam::Message.new(code: :password_too_short,
                          values: { shortest: 12 })
said.to_s                                 # "a password is 12 ..."
Sesam::Message.values_of(:key_unknown)    # [:name, :id]
```

A Message is made only for a code in `MESSAGES` with exactly the values
its English names, and the table is frozen: an application's test can
assert that its own table has every key of `MESSAGES`, each with the
values `values_of` gives. The codes and their value names are part of
sesam's interface; one added, renamed or dropped is a change to it.

What is not translated, being vocabulary a page turns into words of its
own: the JSON keys and the `field` named, `via` (`credential`, `lan`),
`how` (`password`, `passkey`, a pair such as `password+totp`, `link`,
`as`, `key`, `lan`, `app`),
the caller's name (`lan:ADDR`, `APP:NAME`), the ways in of
`X-App-Sign-In` (`password passkey recover`), the headers and the
cookies' names. Moments are ISO 8601 with their offset, numbers are
numbers: formatting either is the page's. The passkeys' `name` (by
default `Sesam`) is what the browser's own dialog shows, and the
application gives it in its language. What is said on the server's
output (a link that could not be handed over) is for whoever runs it,
in English.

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
  write: the locking on PostgreSQL and MySQL is not exercised by it,
  only the statement asked for.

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
  made is withdrawn, and the invitation open before it was withdrawn
  by it), the failure said on the server's output alone.
- A JsonStore rewrites its whole file on each change and reads it
  whole in each transaction: made for a household's users, not
  thousands. Its lock holds between processes of one machine; a
  network filesystem's locks are not to be trusted. An application's
  own tables are not in its transactions, so a hook's audit row is
  kept apart from the change.
