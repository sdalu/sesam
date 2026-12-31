# Passwords and sessions

Back to the [README](../README.md).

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
decimal) matches nothing, and so does one whose cost is out of bounds
(`Password::BOUNDS`: N a power of two from 2^10 to 2^20 and below
2^(16r), r and p from 1 to 16; `digest` refuses the same) or the KDF
refuses: `match?` never raises over what is kept.

## Sessions

Under the path `/`, with the cookies' own names:

```ruby
session = Sesam::Session.new(secret, lifetime: 30 * 86_400)
attributes = session.cookie_for("alice", "/", how: "password",
                                gens: users.gens("alice"))
# set it as the response's `session.cookie` (Rack's set_cookie)
session.forget("/")  # the attributes that drop it
```

Under another, with names of the application's
([The cookies' names](#the-cookies-names)):

```ruby
session = Sesam::Session.new(secret, lifetime: 30 * 86_400,
                             cookie: "app_session",
                             ceremony: "app_ceremony")
attributes = session.cookie_for("alice", "/app", how: "password",
                                gens: users.gens("alice"))
# set it as the response's `app_session` cookie (Rack's set_cookie)
session.held_from(env, "/app")
# => Held(name: "alice", issued: MILLISECONDS, how: "password", by: nil,
#         sessions: GEN, given: GEN, giver: nil, id: nil)
session.forget("/app")  # the attributes that drop it
```

### The secret

The secret (32 bytes or more of randomness: a String any shorter is
an ArgumentError, from `Session.new` as from `Tokens.new`) must
outlive the process. The token service is the session's, made from
that secret under a key of its own (`Settings#tokens`, nil where no
session is given).

### Rotating the secret

To rotate the secret, give `[current, *previous]` in its place:
cookies and tokens are signed under the current one and read under
any, so no one is signed out; drop the previous one once the longest
thing it signed has lapsed. The two lifetimes are apart: a session
lasts `lifetime`, and a token of the application's
(`sesam.token(..., seconds:)`) up to a day (`Tokens::LONGEST`), so a
`lifetime` of half an hour does not make half an hour enough: a
token of a day made before the rotation is refused once its secret
is dropped. A mailed code's digest is
under the current secret alone (`Tokens#digest`): a code sent just
before the rotation is refused, and the user asks for another; it
lasts minutes, so nothing more is lost. `Sesam::Totp.new` takes the
same: a sealed app secret names its key, opens under whichever it
is, and is sealed again under the current one at its next code
accepted, so the previous key is dropped once every enrolment has
served a code since.

With several processes, or a restart that replaces them one after the
other, a process still on the old secret alone refuses what a new one
signs: its users are signed out, back and forth, until the last has
restarted. Rotate in two deployments then, each finished before the
next:

1. `[old, new]` everywhere: every process signs under the old secret
   still, and reads the new one;
2. `[new, old]` everywhere: whichever process reads it, a cookie or a
   token of either is known;

then `new` alone, once what the old one signed has lapsed. The same
goes for `Sesam::Totp`'s keys, or an app's code is refused by a process
that cannot open its secret. A code mailed is refused by a process on
the other step meanwhile, its user asking for another.

### Sessions kept in the store

A session is its cookie and nothing else: nothing in the store says which
there are, one browser's sign-out drops its cookie and leaves a copy of it
good, and only all of a user's are ended at once. With `own_sessions: true`
each has a row besides (`user_sessions`), and a cookie counts while its row
is there:

- the user lists them and ends one alone ([Managing
  sessions](routes.md#managing-sessions));
- signing out ends that session, a copy of its cookie too;
- signing in again from a browser ends the one it held, once the answer
  carries the new cookie: a request failing after it leaves both as they
  were. A middleware of the application's that fails once the answer was
  made is past that: the session replaced has ended, and the new one, whose
  cookie went nowhere, stays in the list until it lapses.

It costs a write at each sign-in, a read more at each request with a
session, and a write a quarter of an hour at most for each in use (`seen_at`,
made after the answer; on a JsonStore, a rewrite of the file). Turned on, or
off, it signs everyone out once: a cookie without a row is no session where
rows are kept, nor one with a row where they are not. Turned back to what it
was before those cookies lapsed, it lets them in again, ended meanwhile or
not: end every session first (`users.names.each { users.end_sessions!(it) }`).

A row holds the user, how and by whom the session was given, the browser's
`User-Agent`, and when it was given, last seen and lapses; no address. It
goes when the session is ended, when all of them are, or at their next
sign-in after it lapsed. The rows of who never comes back stay until
the command `sessions sweep` ([The command](command.md#the-commands)), or
`users.sessions_lapsed!` called outside any transaction: a daily task for
either, which removes every lapsed row, anyone's. The table's moments are
whole milliseconds since 1970, not seconds.

A sign-out inside a transaction of the application's that then keeps nothing
keeps the row too: this browser's cookie is dropped, a copy of it opens as
before.

The application's code has them too: `users.sessions_of("alice")` (each with
`id`, `how`, `by`, `agent`, `created_at`, `seen_at`, `expires_at`), and
`users.session_ended!(id)`. A cookie the application makes itself
(`Session#cookie_for`) has no row, and is no session then: sign in by
`sesam.sign_in`.

### How a session was given

A session says how it was given (`how`, one `Session.how?` takes):

- by its user's own proof, `password` or `passkey` (the proofs
  playing `first` in `Proofs::ALL`), followed by a second one where
  the application asks for it, the pair written `F+S`
  (`password+totp`; those playing `second` are `passkey`, `totp` and
  `code`; every one is in `Proofs.hows`; `Held#proofs` and
  `Caller#proofs` split it);
- or on their behalf by the application, `link` or `as`, with `by`
  naming who gave it.

Those two are marked (`Held#marked?`):

- they last `marked_for` (an hour unless `Session.new` is told; one
  longer than `lifetime` raises, told or not, so a `lifetime` under
  the hour needs a `marked_for` given);
- and sesam's routes that change a way in refuse them.

### How long a session lasts

A session lasts what the settings say when it is read: one whose
expiry lies past its issue plus the current `lifetime` (`marked_for`,
for a marked one) is refused. So lowering either signs out whoever
holds a session given before, a minute old too, its expiry being the
old one's; raising either leaves those given as they were.

### Generations

A session is given under its user's generations (`Users#gens`: 16
random base64url characters each, `sessions`, `given` and `ways`),
and its cookie carries the first two, as
`NAME:ISSUED_MS:SESSIONS:GIVEN:HOW:BY`, signed under a key derived
from the secret for session cookies, then from the path the cookie is
given for ([The cookie](#the-cookie)), so that no token passes for
one, nor a cookie of another path. No other format, nor a cookie
signed under any other key, is read. A session a user acts as another by
(`HOW` is then `as.GIVER`) carries that user's own `sessions` too, and
ends with it ([Signing in as someone](fronts.md#signing-in-as-someone)).

### Ending sessions

- `Users#end_given!(name)` ends what was given on a user's behalf (a
  marked session, a one-shot link, an application's token still
  pending) and leaves their own sessions;
- `Users#end_sessions!(name)` ends both.

A way in changed by a call ends neither: `Users#password!` and
`Passkeys#clear` leave the user's sessions open, so an administrator
taking an account back calls `end_sessions!` and `end_given!` too
([Taking an account back](users.md#taking-an-account-back)).

Each writes a new random generation, so a session given the very
millisecond before ends too, and a name removed and added again holds
none of the old sessions. No one session or token is ended alone:
none is stored.

### Withdrawing links

- `Users#uninvite(name)` withdraws their open invitations, a mailed
  recovery link among them;
- `Users#recovery_withdrawn!(name)` their recovery links alone, an
  administrator's invitation kept.

Every change of a way in, whoever makes it, calls
`Users#recovery_withdrawn!` in its transaction and renews the user's
ways generation, an administrator's call included:

- `Users#password!` and `#unpassword!`;
- `Passkeys#add`, `#clear` and `#remove`;
- `Totps#enrol` and `#remove`.

After one:

- a link mailed before opens nothing;
- a second step or a ceremony begun before closes;
- and a change the user proved before is refused (409
  `change_conflict`).

An application calls `#recovery_withdrawn!` when it changes the
address recovery mails to.

### The cookie

A cookie is Secure, HttpOnly, SameSite=Lax, its path `cookie_path`
(`/` unless given; it scopes the cookies and routes nothing). A
forged, tampered or expired cookie reads as nil.

A session cookie opens only under the path it was given for: changing
`cookie_path` signs everybody out, a longer or a shorter path alike.
A browser keeps the cookie of the old path beside the new one's until
it lapses, and may go on sending it, first where its path is the
longer; no sign-out reaches it, since a cookie is dropped under its
own path alone. Read under the new path it is nobody's, and hides
nothing: every cookie of the session's name is read, in the order
sent (sixteen at most), and the first that opens and has not lapsed
is the session. Each spelling is a path of its own, `/app` and `/app/`
as well, as they are to a browser, which holds a cookie for each. A
ceremony's cookie is not bound to its path: it lasts minutes and is
spent once.

One limit: a path taken up again within a session's `lifetime` revives
the cookies given under it before and never signed out there, which
browsers still hold. Change the cookie's name with the path then.

### The cookies' names

`Session.new` takes them, `cookie:` the session's and `ceremony:` a
passkey ceremony's: `__Host-sesam_session` and
`__Host-sesam_ceremony` unless given. A ceremony's is followed by its
kind (`__Host-sesam_ceremony_sign_in`; `Session#ceremony_name(kind)`,
the kinds in `Tokens::CEREMONIES`), so that a ceremony begun in one
tab closes none of another kind open in the next. A browser keeps a cookie named
`__Host-` (in any case) only where it is Secure, its path `/`, and it
names no Domain, as sesam's are: a sibling subdomain, which may set a
cookie for the whole domain, can plant none under such a name, so that
no one is signed in to another's account by a page beside the
application. Browsers take `http://localhost` and `http://127.0.0.1`
for secure, so the names serve in development too.

- Under a `cookie_path` other than `/` a browser drops a `__Host-`
  cookie, and a sign-in would sign no one in: refused, a
  `Sesam::Settings::Error` at boot and an ArgumentError from
  `cookie_for`, `ceremony_for`, `forget` and `held_from`. Name both
  names then, without the prefix: a sibling host can set one under
  those names. `__Secure-` may begin them, and wants no path.
- Two applications of sesam on one host, each at `/`, name their own,
  both names each (`__Host-shop_session`, `__Host-shop_ceremony`):
  under the same names each sign-in overwrites the other's.
- Each is a cookie name as RFC 6265 has it, no space nor any of
  `()<>@,;:\"/[]?={}`, and the session's is neither the ceremony's nor
  that followed by a kind, or `Session.new` raises an ArgumentError:
  one name for both would have a passkey ceremony overwrite the
  session.
- Changing the session's signs everybody out; changing only the
  ceremony's leaves every session valid and closes the passkey
  ceremonies begun, whose answers are 422 `ceremony_closed` (their
  users start again).

### What the server holds

Nothing on the server holds a session: its holder decides whether the
name still counts, its `sessions` generation (and a marked one's
`given`) against the user's; `issued` serves `fresh_for`, and names
the session a confirmation's failures are counted by
(`confirm_by_credential`, each kind of proof apart: a right one
forgets its own kind's count only).

