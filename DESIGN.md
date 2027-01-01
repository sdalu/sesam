# Design

## Pieces that hold no state but what they are given

Each piece takes what it works on as arguments and keeps nothing
between calls but its configuration (Throttle's count aside): no
database, no global settings, no framework. An application wires
them; a test builds them with a line.

## Passwords: scrypt from OpenSSL

`OpenSSL::KDF.scrypt` is in the standard library, so no native gem
(bcrypt, argon2) is needed. The cost (N=2^14, r=8, p=1: 16 MiB and
some tens of milliseconds) is written in the hash beside the salt, so
a later cost still checks an older hash. A right password rewrites a
hash weaker than the cost, in work or in memory, and never one as
strong or stronger: a cost set lower, or a hash made elsewhere at a
higher one, must not weaken what is kept. An unknown name is to be
checked against a decoy hash by the caller, so that both take the same
time, as long as the known name's hash is at the cost: one kept at
another cost checks in another time, which tells a known name, a
weaker one until its next right sign-in rewrites it, a stronger one
for good. `match?` answers false for anything it cannot read rather
than raising.

## Sessions: signed, not stored

A session is a name, the moment it was given and its user's
generations, signed with HMAC-SHA256 and an expiry: no table to sweep,
nothing to look up per request. Not the API key in a cookie: a stolen
session is a session, while a stolen key would also be every program's
bearer token. The price is revocation: nothing on the server holds a
session, so a user's sessions end by a generation kept with the user
(`sessions_gen`), renewed to end them, which a session must carry to
count, checked by whoever reads the session. Random, not a moment nor
a counter: a session given the millisecond its user's sessions end
would pass a moment compared, and a counter would start over for a
name removed and added again, reviving its old cookies. The secret
rotates as a list, current first: what is signed is under the current
one and what is read may be under any, so a rotation signs no one
out, and the previous one is dropped once its cookies have lapsed.

Signing out drops one browser's cookie and nothing more: a copy made
elsewhere counts until it lapses. Signing out everywhere (`DELETE
/sessions`) renews the sessions generation, and is confirmed as a
change of a way in is: a stolen cookie alone must not sign the real
user out of every browser they use. Alone means with nothing else:
for a user who can give no kind a list names (no password, passkey or
app, and no mailed `code` asked), a session fresh within `fresh_for`
is the proof, as for every change of theirs; where `code` is asked,
`GET /session` says `["code"]` in `confirm`, never `["fresh"]`.

A session says how it was given: by its user's proof (a password, a
passkey) or on their behalf (a one-shot link, an administrator acting
as them), and then by whom. An application can give a session from
any route of its own, and nothing told that apart from one its user
proved; so it says, and a session given on a user's behalf changes no
way in through sesam's routes, the ones no application can stand in
front of: a silent session must not become a lasting takeover by
adding a passkey. What else it may not do is the application's rule,
read from `how`, `by` and `issued`. The mark rides in the cookie,
after the generations: nothing is stored per session. A marked
session is short (an hour unless told), since it cannot be ended
alone. What can be ended at once is everything given on a user's
behalf: a second generation kept with the user (`given_gen`), beside
the one their sessions end by, which a marked session must carry too,
so that the impersonation is ended without signing the user out of
their own, as a one-shot link and an application's token are (bound
to both generations: Tokens::PURPOSES). Ending one session or one
token alone would mean a list of what was ended, kept until each would
have lapsed and read at every request: a table for what short
lifetimes and the generations already cover.

How recent a proof is reads from the session's moment, and setting a
password gives the session again, newly stamped; so a first password,
with no current one to check, wants a proof of the last `fresh_for`
itself, or a stale session held by someone else would set one and come
out a fresh proof, and with it the rest of the account.

A change of a way in (a password, a passkey added or removed, a new mail
address, which can reset a password) is confirmed by one rule, which
sesam's routes and the application's (`sesam.confirm!`) all run: by
default the current password where there is one, which proves the moment
whatever the session's age, or a passkey of theirs, or another kind a
list names that the user can give (below: their app where no password
can be asked), and where nothing else remains (no kind named that they
can give), a fresh proof. What confirms is whatever `sign_in`, `second`
or `confirm_only` names: a kind trusted to sign in, or asked as a second
proof, is trusted to confirm, so no setting takes one out of that set. A
recent session alone would let whoever finds a browser left open within
`fresh_for` move the account's way back in elsewhere; a password is what
such a browser does not hold. So a fresh proof is offered only where
nothing a body carries can be given: not beside a password, a passkey,
an app or a mailed code, whatever the application asks, and a code that
cannot be sent never falls back to it. That costs availability: a user
whose only way is a mailed code, and whom the application cannot mail,
cannot confirm a change at all: the code asked is 422 `code_not_sent`,
and the change without it 403 `confirmation_required`. The way out is an
invitation, which sets a password on its link alone. A password's
failures count as a sign-in's, under the same keys, so that it is no
second place to guess a password; a password not given is no guess, and
is not counted. What the rule asks is said to the page (`confirm` in
`GET /session`) from the same predicate, so that a page never works it
out again.

A passkey in `sign_in` confirms as a password there does, whether
`second` names it or not. Its assertion proves the moment as a
password does, its user verified by the authenticator, and is what
a browser left open does not hold either; leaving it out made a
passkey-only user's every change ride on a fresh sign-in, the very
proof a browser left open within `fresh_for` gives. Only a passkey
recorded as verifying its user (registered discoverable) is asked: a
security key kept for possession proves who holds the device, a
second step's worth, not the person, and is registered only where
`second` names passkey: elsewhere it would serve for nothing. A
passkey signing in asks no
second step: it already verifies its user, and a second proof after
a sign-in stays what `second` says, so an application adding
passkeys to `sign_in` changes no one's sign-in. `second` names a
passkey to ask it after a password, `confirm_only` to keep it as a
proof alone, a way in it is not.

The role lists are given, never worked out from the objects given:
a list filled in from them (passkeys wherever a Passkey is) would
let adding an object change who can sign in. Each list is
checked against what it can do when the Settings is made: a kind
that cannot play the list's role, a list asked of nobody (`second`
with `sign_in` empty, passkey alone after passkey alone), and
settings admitting nobody are refused there, not found at a request.

A passkey is confirmed at its challenge, before the authenticator
makes one that could not be registered, and the challenge is kept
in a token of what it is for (`ceremony.register`,
`ceremony.register_key`, `ceremony.sign_in`, `ceremony.invited`,
`ceremony.invite_key`, `ceremony.second`, `ceremony.confirm`), naming
whom: an answer counts only for the ceremony and the caller it was
asked by. Were a passkey
added on a user's being
signed in alone, any session left open, or a key, would add its own,
sign in with it, and come out a fresh proof, the first password and
every confirmation with it. Asking the authenticator to verify its
user would not close that: a software authenticator claims it.

The rule takes its proof from the body under sesam's names
(`current`, `credential`, `totp`, `code`), so that each proof (a
password, a passkey assertion verified with its user, an app's code,
a mailed one) is one word in `confirm`, not a new signature for every
application. Each is a kind of the proof registry (Sesam::Proofs, one
file in lib/sesam/proofs), which says where a body carries it
(Proof#field, #extras), whether it is asked by default (#default?,
#asks_second?, #gives_way?, #preferred?, #confirms_alone?), whether it
is a way in (#way_in?), how its tries are counted (#bound,
read by one routine, Web::Limits#bounded), what proves it (#holds?,
through its prover: #prover names the web's route set that asks it,
with a challenge or a code sent, and checks and spends it), the token
purposes it waits on (#purposes, which Tokens::PURPOSES takes in),
the refusal of its routes where it is not offered (#off), and what a
reset does to it (#reset): the confirmation, the second step, the
hooks' defaults and an invitation's resets read these rather than
naming kinds (test/proof_registry_test.rb holds them to it). API
keys are the one reset of no kind: a key is a credential a caller
holds, not a proof a body gives. A new kind is its file and its
entry in Proofs::ALL, and, where a body carries it, its prover (a
route set in Web::SETS), the field its reset reads where it has one
(in Settings::Policies: its values in VALUES, the issuers whose
policy holds it in FIELDS, why it answers nothing in #unanswered; a
reset asks it by Settings#drops?, and a recovery link's policy has
no `totp`: the mailbox alone never takes off an app), and the
message codes it says (Sesam::MESSAGES). A confirmation takes
#holds? in two
halves: #checked before the change's transaction, writing nothing,
then #spent! inside it. A costly kind splits there (a password's
scrypt, and a new password's, are run before; a passkey's assertion
is verified against the record and challenge as read, its ceremony
and counter spent inside, refused where either moved), so no write
lock waits out a KDF or a signature; a cheap kind (an app's code, a
mailed one) is checked before too, its guess counted, and only spent
inside (its step, its token), so that a wrong one is refused before
anything costly is made for the change. An open route
runs no KDF before it has found and counted what the request spends:
an invitation's new password is hashed once its token is found open
and the proofs its spend asks are given, outside the spend's
transaction, which finds it again. A changed password is hashed the
same way, after its confirmation's proofs are checked and before the
change's transaction (Confirm#changed!'s `prepare:`), so a wrong
current password, a wrong code, or a caller the throttle refuses,
costs no hash of the new one.

A user's mail address is the application's, as their names are, and so
is the mail: sesam gives the pieces a change of it needs (the user
confirmed, a single-use token for the application's purpose) rather
than a table of addresses and a mailer of its own, which would make it
hold personal data and choose how a household is written to. An
application's purposes are kept apart from sesam's ("app." before
them), so no token it makes is a one-shot link.

Every token is one service's (Tokens), each for one purpose of
Tokens::PURPOSES, a frozen row saying how long it lasts at most and
which of its user's generations it is bound to: none (a sign-in's
ceremony, with no user yet), `ways` (the sessions and ways
generations: a pending second proof, a TOTP enrolment, a mailed
code, a ceremony, so that a change of a way in kept meanwhile closes
what waits between two calls), or `given` (the sessions and given
generations: a one-shot link, an application's token). One rule for
all: the MAC, the expiry, the purpose, the user there, the bound
generations equal, and not spent. A token spent inside a Change is
held to the generations that Change compared, before its own
renewal of the user's ways: it closes nothing it spends itself.
A token issued right after a confirmation (a register ceremony, a
pending TOTP enrolment) is bound to the generations that
confirmation held (`Confirm#confirmed_gens`), never to ones read
again: a reset between the two gives a token no later read accepts.
A token is signed, not stored: no table of tokens, no meeting with
invitations, whose newest withdraws the others and whose spending sets
a way in. It is signed under a key derived from the secret and its
purpose, so that a token never passes for a session cookie, nor a
cookie or another purpose's token for it. It is spent once (Spent,
kept in the store until it lapses, so that every process sees it and
a restart reopens none), in the transaction of what it guards. Only
the application's code makes a one-shot link: sesam has no notion of
who may, and recovery never does, since a
link mailed on request would make the mailbox a silent credential,
where an invitation spent is loud (a password replaced, sessions
ended, the application told).

An application may have them kept all the same (`own_sessions`), for a page
where a user sees and ends each. It is a setting, not the rule, since most
have a few users, whom ending every session serves as well, and the table,
the read at each request and the rows to sweep are then for nothing. The
cookie stays what proves the session, its generations what ends them all:
the row is asked besides, and its absence refuses, so that no path ending a
user's sessions depends on the rows being right. A cookie of one setting is
refused under the other, both ways: with rows, one that has none could be
neither seen nor ended; without, one ended alone would be good again. The
row says when it was last seen a quarter of an hour late at most, written by
the outbox: a write in each request would make every reader a writer, and
one failing would fail a page for a date. No address is kept, a person's
whereabouts being more than the page needs to tell one browser from another.

Its anatomy:

```text
base64url('NAME:ISSUED_MS:SESSIONS:GIVEN:HOW:BY EXPIRY_S')
  . base64url(HMAC-SHA256(key, payload))

a session: key = HMAC-SHA256(HMAC-SHA256(secret,
  "sesam cookie session"), COOKIE_PATH); HOW is "as.GIVER" where a
  user acts as another, GIVER their own sessions generation; ISSUED_MS
  is "MOMENT.ID" where the session has a row (own_sessions), ID its own
a token: NAME:GENS:ISSUED_MS:NONCE:DATA, NONCE (12 random bytes)
  and DATA base64url, key = HMAC-SHA256(secret, "sesam token PURPOSE")
a ceremony cookie: a token of the purpose ceremony.KIND, its DATA
  the challenge
```

The random bytes make two tokens for the same purpose, user, data and
millisecond two tokens, so that spending one leaves the other open.
A token signs its issue time, as a session does: one issued more than
the skew ahead of the reader's clock is refused, and so is one whose
expiry is past its issue and its purpose's longest. Its expiry alone
would not tell a short token issued ahead from one issued now.

What a stamp carries reads back as UTF-8 text, and a value that is
not valid UTF-8 is refused like a forged one, so that a name read
from a cookie or a token is never binary.

A passkey ceremony is two requests, and the challenge must reach the
second before any session exists: it rides in a cookie of its own,
holding a token of the ceremony's kind (`ceremony.KIND`, five minutes),
the challenge as its data. A key per kind: no session, nor another
kind's ceremony, passes for one, whatever a user is named; and bound to
its user's sessions and ways, as a pending second proof is, so that
ending them, or changing a way in, ends a ceremony begun. A cookie per
kind too: a browser's tabs share its cookies, and with one for all, a
sign-in page asking its challenge as it loads would close the
registration open in another tab, whose device already holds the
passkey. A route answering two kinds takes the one whose challenge the
answer signs, unverified there: it chooses a ceremony, and the
verification judges it.

A challenge nobody can forge is as safe held by the client, but not
spent by it: dropping the cookie spends it for an honest browser only,
so the token is spent in the store (Spent), in the transaction of what
it proves. A registration's answer that does not verify rolls that
transaction back, so it spends its ceremony in a transaction of its own,
as an invitation's answer and a confirmation's refused do (a proof kind
says what it spends alone: `Proof#refused`): a saved cookie must not try
again for as long as the token lasts. A synced passkey's counter stays
at 0 and cannot tell a replay.

A session cookie is signed under a key derived from the secret for
session cookies, so that no token, each signed under a key of its own
purpose, passes for one. The key is derived from the cookie's path
too: a browser holds one cookie for each path it was given one under,
and a sign-out drops the current path's alone, so that a session read
whatever its path would sign in again after a sign-out, once the
application had moved. The path is bound into the key, not written in
the cookie, which needs no field to compare. A dead cookie of the
name may then come before the live one, so every one of the name is
read. Before 1.0 sesam reads no legacy format: a change of the key or
of the format signs everybody out once.

The cookies' names are parameters, the application's own, and begin
with `__Host-` unless given. A subdomain may set a cookie for the whole
domain, and a request does not say who set one: a sibling planting its
own session's cookie would have its account used for the visitor's.
The signature cannot tell, the cookie being genuine; the prefix has the
browser refuse it. It asks for the path `/`, so a session of another
path wants names given: no name is worked out from the path, since the
protection would then go without a word, and the application that gives
it up says so by naming the cookies.

## Tables of its own, migrated apart

sesam's tables carry what signing in needs and nothing an application
might add: a person's names or address are the application's, in a
table keyed by the user. Two migrators altering one table would leave
neither owning it, so sesam keeps its own version table and runs
first, and its first migration makes each table only where missing,
for a database that held them before sesam. A database past what this
sesam knows is refused, not migrated down. A later migration changes
only what a database needs: a passkey's public key made text where a
String has a length (MySQL), SQLite left as it is, since copying a
table anew to change a length it ignores is a risk for nothing; a
passkey's credential id made varbinary (MySQL) or text (PostgreSQL),
since an id is up to 1364 characters and two may differ by case alone,
which MySQL's usual collation ignores; a passkey's counter made
64-bit, since WebAuthn's is unsigned 32-bit and a signed 32-bit
column refuses half of it; an index on `user` where a table has none,
since every read and delete of a user's rows goes by it, and no
second where a unique key on `user` is one already (`invites`). The
migration that made moments integers converts a column only while it
still holds a time: on a database whose DDL no transaction undoes
(MySQL), a run stopped part way keeps what it did, and the next run
completes it, converting nothing twice. Every step is written so: it
looks before it adds a column, a table or an index.

An application migrates as it starts, and its processes start together,
so a migration holds a lock from before it reads the version its steps
start from until the last one: with the version read outside alone, a
process would start from steps another has done, or an older sesam take
a newer one's tables downwards. It is read once before the lock too, and
at the newest nothing more is done: most starts have no step to do, and
a start should neither wait for a writer nor scan the application's
tables. Any other version is read again under the lock before anything
is decided. PostgreSQL and MySQL have an advisory lock for it, sesam's
own id, as an application's migrations run by Sequel may hold Sequel's.

SQLite has its write lock, which one transaction around every step holds
from the start, and which makes the whole run one thing kept or not.
Threads of one process take turns before it, for as long as it takes:
one waiting for the write lock would give up at its connection's
timeout. That transaction has to be sesam's: SQLite turns foreign keys
off only outside one, and a table made anew under them, its old one
dropped, could take with it the application's rows that cascade on it.
So a call inside a caller's transaction is refused, and what no longer
runs under the constraint is checked before it is kept (`PRAGMA
foreign_key_check`), against what was broken before, which is the
application's.

A row a step does delete (an invitation) has its keys' `ON DELETE`
applied by a temporary trigger each, which is how SQLite applies them:
rows are matched and the application's triggers fire as they would,
where a delete written here would have to imitate both. SQLite changes
no column's type in place: Sequel makes the table anew, and what the
application put on the old one, a trigger, a partial index, would go
with it unsaid, a unique one first missed by the rows it should have
refused; it is made again from its own SQL, read before. Two of an
application's triggers are refused rather than guessed at. One naming a
column a step drops: SQLite lets the column go where the trigger writes
it, and every write firing it fails from then on. And any, where a
cascade comes back to a table it went through: the keys' triggers must
then fire inside themselves, a setting of the whole connection, under
which the application's would too, on to rows SQLite leaves alone.

A database with `servers:` is refused where there is a step to do, and
only there: the lock is one connection's, but a primary and its replica
at the newest have nothing to lock, and an application on them calls the
migration at each start. The version is the primary's, since a replica
may lag: read behind, it would refuse a start, and read ahead, on a
primary put back from a backup, it would pass one. A SequelStore reads
from the primary for the like reason: a replica behind would let in a
password changed, a session ended or a key withdrawn, and holds nothing
a transaction has not committed.

The names a step would refuse (two alike but for case, one no user could
be given) are looked at before the first, not at that step, so that a
refusal leaves the older sesam its database, on PostgreSQL and MySQL
too.

Every moment sesam keeps is an integer, milliseconds since the epoch,
never a time column. A time column reads through the Sequel timezone
of the process reading it, a setting that belongs to the host and
that a console or a script may lack: rows written as UTC and read as
local time shift by the offset, and an ended session counts for an
hour more. An integer reads the same everywhere. Milliseconds, not
seconds, because sessions are stamped to the millisecond: in seconds,
a session given earlier in the very second its user's sessions were
ended would still count. The migration that made them integers reads
each old time as the migrating process reads it, so it is right only
where the host migrates with the setting its rows were written with;
nothing in a naive time says which that was. Answers give a moment as
ISO 8601 to the millisecond, its offset said.

A user's name is theirs whatever its case: a name differing from
another by case alone is refused, as reserved names are compared,
since nobody reading an audit tells them apart, and a database
comparing without case would take one for the other.

Keys and invitations are 256 random bits, kept as SHA-256 digests: a
fast digest loses nothing against that much entropy, and a lookup by
digest tells a guesser nothing a guess would not. Names an
application keeps for itself (an audit's `root`) are given, not
built in.

## Two stores, one set of calls

A tool for one household need not run a database to sign its users in,
so the tables sit behind a store: the application's Sequel database
(SequelStore) or a JSON file of their own (JsonStore), both answering
the calls of lib/sesam/store.rb, and the suite runs once on each. The
calls match by equality alone, anything else (a name's case, an
invitation's expiry) filtered in Ruby: the tables hold a household's
rows, and a richer query language is a second database engine to keep
honest. A transaction inside another joins it, as Sequel's do, and a
rollback undoes the whole: a change is kept whole or not at all, and
savepoints would let half of one stand. A block left early (return,
break, throw) keeps its writes on both, as Sequel's does: one rule for
both stores, the refusals raising. The outermost transaction may be the
application's own, opened on its Sequel, which the store's joins:
`rollback!` undoes that one by Sequel's own means, marked to roll back
at its exit, then left by Sequel's Rollback, so that a savepoint of the
application's catching the exception keeps no half of a change written
before it. What catches it lets the block go on to its value, which
would pass for a change kept: the store's transactions answer nil then,
told by the `rollback_checker` Sequel gives each outermost transaction,
while the application's own is Sequel's to answer. In a thread being
killed, whose ensures alone run, a transaction keeps nothing on either
store, since its block may have been cut anywhere, while a lone write is
whole and is kept: a recovery link whose mail the process's exit cuts is
withdrawn by one, and would hold back the next ask after the restart
otherwise. An ArgumentError the block raises, a refusal of what a caller
gave, reaches the caller as itself on both, though Sequel's sqlite
adapter counts ArgumentError among the driver's errors: a caller's
mistake is not the database's, which SequelStore still raises wrapped. A
transaction or savepoint of the application's own Sequel, around the
store's or inside its block, wraps the ArgumentError as it passes, and
it stays wrapped: SequelStore unwraps only what its own transaction
wrapped. A store does not cascade: Users and Passkeys check that a user
exists in the transaction that writes, and Users removes what was a
user's itself, the same on either.

What two writers may race for is a key of the store's (Store::KEYS),
held by JsonStore under its lock and by SequelStore's unique indexes,
not a check read before a write: a check passes for both writers
wherever a transaction does not lock what it reads. `insert` raises
`Sesam::Conflict` on a taken key; `claim` answers false instead, by
the same plain INSERT inside a savepoint, since a unique violation
rescued inside a PostgreSQL transaction leaves the transaction
aborted, and undoing the savepoint alone keeps it going. Not INSERT
IGNORE (MySQL), which ignores more than a taken key: a value too long
is cut and a NULL defaulted, and a registration would succeed with a
credential id that is not the one given. A row
with a nil among a key's values holds none, as in SQL.

Keys added to data already there meet what they now forbid. A user's
several invitations become one, the newest open one, else the newest:
the newest withdrew the others, and a closed row opens nothing. Two
names differing by case alone are refused instead, before anything
changes: either may be the person, and only the application knows.

JsonStore is one document rewritten whole, not a log appended to: at a
household's size the rewrite costs nothing, while a log needs
tombstones for what is deleted (a spent invitation, a passkey gone)
and a compaction to bound it. Not JSON with comments either: sesam
writes the file whenever a passkey's counter moves at sign-in, and a
comment would be gone at the first. The lock is a file beside it,
since the document is replaced by rename and a lock on it would stay
with the old one; each transaction reads the document afresh under it,
as another process may have written. The file holds password hashes
and key digests, so it is made readable by its owner alone. A rewrite,
a new file, is given the old one's group before its mode, and no access
for a group where that one cannot be given: a file takes its
directory's group, or its writer's, and the hashes would be open to
whoever is in it. The lock
is made with the document's access: a narrower one would shut out of
the document an account it is shared with, or the application where
root's tool made the lock.

What waits for a transaction's end is run by the store, not by the
transaction: Sequel says which blocks are due (a savepoint's go with
it), and SequelStore runs them once its own outermost transaction has
ended and given its connection back, as JsonStore does with its lock.
A block may then wait for another thread that calls the store; and all
of them run though one raises, since the change is kept by then, and a
hook of the application's failing would otherwise take its notice with
it. The first failure is raised after them, never swallowed: a request
it leaves answers without its cookies, as with any exception. In a
transaction the application opened itself, or on another store object,
there is no end the store sees, and Sequel's own rules hold.

A fork copies a transaction another thread has open, and shares its
lock: a flock belongs to the open file, not to a process. The child's
copy could only lose what it writes, and hold the lock for as long as
the child lives, so it is dropped at the fork itself (`Process._fork`,
which `fork` and `IO.popen("-")` call; and `Process.daemon`, which
forks without it): waiting for the child's next call would leave an
idle one holding the others. The child closes its copy and never
unlocks it, which would unlock the parent's in mid transaction; the
parent unlocks before it closes, so that a copy not closed yet holds
nobody. A SharedThrottle's file is let go of at the fork the same way
(Forks has both).

## Sequel: an optional require

`sesam/sequel` loads SequelStore and `Sesam.migrate`, and `sequel` is
not in the gemspec: an application keeping its users in a JSON file
runs no database and pulls none in. What both stores raise
(`Sesam::TooNew`, `Sesam::Conflict`) lives with sesam, so the JSON
side never names the Sequel side. Missing, the require says which gem
to add; the floor (5.100) is stated in the README, since a gemspec
no longer holds it.

## Passkeys: an optional require

`sesam/passkey` is loaded on its own, and `webauthn` (with its CBOR
and COSE gems) is not in the gemspec: an application signing in by
password alone pulls none of it in. Missing, the require says which
gem to add rather than failing deeper.

The origin is configured, never read from a request: WebAuthn binds a
credential to the origin the browser sees, and behind a proxy the
request says what the proxy wrote. Signing in names no credential
(no allow-list), since listing the accepted credentials would tell
anybody which users exist; the credential's id says whose it is, and
only one registered here counts, whatever its signature proves. The
user handle the authenticator returns must name that owner too, and
to sign in it must be returned: a discoverable credential always
returns the handle it was made for, so one naming someone else, or
none, is not the credential registered for that user.

A passkey that names no credential must be discoverable, kept by the
authenticator, so registration requires a resident key. It also asks
for the credProps extension, whose answer sesam never reads: Firefox
on Android passes the resident-key requirement on to the phone only
when credProps is asked for, and otherwise makes a passkey that
registers but can never sign in.

A credential id is registered once, whoever offers it again
(`Passkeys::Taken`, 422 `passkey_registered`), as WebAuthn says:
updating the record would give the id another public key and a
counter from zero, and an assertion verified against the old record
could then move the new one's counter. The counter's compare-and-set
(`Passkeys#seen!`) names the public key verified against as well as
the counter, so a record replaced by any other way is not moved
either.

The same write says when the passkey was last accepted (`used_at`), so
that a lost or forgotten one can be told from the others. It says
nothing of where: no session says which passkey opened it, since a
passkey is not a device (a synced one is on several, and a phone signs
in a computer beside it), and a page naming one "this device" by it
would sometimes be wrong.

A passkey signing in alone requires its authenticator to verify its
user (a PIN, a finger), asked as "required" and checked on the
answer: a device merely touched proves who holds it, which is a
second proof's worth, not a way in. Its registration requires the
same, asked as "required" and checked on the answer: a passkey kept
without it could never sign in, and an invitation spent on it would
leave the account with no way in. A security key given as a second
proof (`discoverable: false`) is checked for possession only, and its
registration only prefers verification, so a key without a PIN can
still be kept for that. The
two are two names (`authenticate!`, `possessed!`), not a flag on one:
an application calling Passkey itself gets the person proved unless
it names possession, so the weaker check is never the one a missing
argument gives.

## The gate in the core, the routes in front of any framework

Who is calling (Access, Credential, Settings) needs a Rack env
and nothing more, so it is in the core, for any Rack application; the
routes need Rack alone (`sesam/web`), and reach an application
through a front of its framework's, each loaded on its own like
passkeys: Sinatra's, bare Rack's and Roda's. One Settings object
carries everything the gate
and the routes read, built once; an unknown key in it is refused
rather than ignored, a typo being a setting silently left at its
default. It is frozen once made, and what changes while the
application serves is held apart from it (Services: the counters and
the outbox), so that freezing the configuration does not pretend to
freeze them, and an application can give its own counters. Every
limit a route counts against is a setting too (`limits:`), each
today's value unless given, checked as the others are: a limit
written as a constant in a route could not be tuned or tested without
editing sesam.

sesam has no deployment presets. What differs between deployments
is what a preset cannot hold: the trusted networks and proxies, the
secrets, the hooks that deliver mail. What a preset could hold is
already a default, and a preset would be a second, derived default
beside it. The recipes are the example applications under
examples/, run by the gate (below).

sesam reaches users through a store, or a callable yielding one: the
application decides how it opens and locks it, and sesam builds Users
and Passkeys on what it is given, with the reserved names. A
request holds its store once: `Request#store` yields the store it
holds open already to whoever asks again (a confirmation's checks,
the proof given, the password change after it), so that a store
which is a lock no request may take twice serves. The
application's part of a change (an audit row) needs the request, so it
is a helper (`changed`), not a callable in the settings, and it
runs inside the change's transaction so that one is kept only with the
other; one it rolls back is refused, never answered as made.
Every change of a way in is a `Web::Change`, one transaction that
first renews the user's ways generation where their generations are
all still the ones the caller's credential was checked under: that
write takes the user's row on every store, so two changes of one
user run in turn, and the later one, its generation gone, is
refused (409 `change_conflict`) rather than kept over the first.
A proof verifies an identity (`Sesam::Identity`: the stored name
and the generations read where it verified), and what it gives (a
session, a pending token) carries those generations, never ones
read again after: a reset between the check and the cookie leaves a
cookie already ended, and a session admitted before its account was
removed and added again confirms nothing against the new one.
A sign-in's second step is no change, and rolls nothing back for a
wrong proof: an application may hold a transaction open around the
whole request, which a rollback would leave with no answer and the
failure not counted. So the proof is checked first, the pending token
spent only once it held, and a refusal after a spend is left to one
case, two completions at once, whose loser is answered that the
sign-in is closed.
Where a read of the user's row decides a write of the same
transaction (their generations, an identity, a recovery link's
check for an open invitation), it locks the row
(`Store#locked`: `FOR NO KEY UPDATE` on PostgreSQL, which leaves a
row referencing the user free to be inserted, `FOR UPDATE` where
another database has it), so a reset on another connection waits
rather than landing between the two. Where a transaction writes both
the user's row and rows of theirs (an invitation spent, withdrawn or
issued, a passkey or an app added or removed, the user removed), it
locks the user's first, one order for all: two taking them in opposite
orders would each wait for the other. The gate's reads write nothing
after them, and take no lock: every request passes the gate, and on
SQLite a transaction takes the write lock as it begins, so a locking
gate would make every request a writer. A key is read, then its
owner's row, then the key again, so that a key outlives no removal
of its owner: a user removed takes their keys with them.
The proof confirming it is checked and spent in that transaction
too, so a proof is spent only with the change it confirmed;
`sesam.confirm!`'s block puts the application's own change there,
given a kind of its own told and withdrawing as sesam's are, and
`sesam.spend!` given `kind:` does the same for the token's user, so
that a change a mailed link completes is audited, closes the links
mailed before and is told after its commit, like one confirmed by a
password. One of sesam's kinds is refused either (ArgumentError):
a hook told
`:password_set` acts on a password changed, never on a change sesam
did not make.
A change of a way in withdraws the user's recovery links in that
transaction too (`Users#recovery_withdrawn!`): a link
mailed before, to a mailbox that may not be the user's alone, would
otherwise undo what they just set; an administrator's invitation is
not the mailbox's, and stays.
The core's writes of a way in (`Users#password!`, `Passkeys#add`,
`Totps#remove`...) do both themselves, in their own transaction
(`Users#ways_changed!`), so that an administrator's call outside any
Change closes a second step or a ceremony begun and refuses a change
proved before it, as a user's own change does. Inside a Change they
are built guarded (`Settings#users_in(store, guarded: true)`, and a
proof kind's reset, which runs in the Change of the invitation
spent): the guard's write is then the one renewal, and the generations
the Change holds stay the ones it compared. What follows a kept change
(`notify`, a mail) runs off the request, in the Settings'
`Sesam::Outbox`: a notice that
fails after the change was kept must not answer it as failed, nor
hold the answer while a mail goes out; its queues are bounded, so a
flood of requests drops events (said by their kind) rather than
growing without end. Recovery asks, which anyone may send, wait in a
queue of their own with workers of their own: a burst of them, open
to all, must never drop or delay a security notice, which only a
kept change sends. An event running past `outbox_timeout` is ended,
so that one hanging mailer does not take a worker for good; at exit
the process waits a few seconds for what is queued, bounded so that
a mailer gone silent cannot hold a shutdown. It is the core's, using
the standard library alone, and the core's Settings makes it (with
its Services):
`require "sesam"` loads nothing of the web layer.
Since a notice may run after later changes are kept, what it tells
beyond the name and kind is what its own change told (`sesam.tell`,
in the change's block), plain values copied and frozen there, never
read back from the store when it runs: two changes kept before the
outbox runs the first would else tell the second's state twice.
A profile (`profile`) is merged beside sesam's answer and
never over it: one naming a key of sesam's raises, since a display
name answered as `name` would pass for the login. The keys are one
list for the two routes merging it: checked against what each
answers, a key of the invitation's check would pass on every
`GET /session` and fail the first invitation read.

Locks are asked for by row, so a transaction needs no more of the
database than to read what is committed, PostgreSQL's default. MySQL's
is REPEATABLE READ, at which a delete finding no row locks the gap
where it looked: two users invited at once each delete, then insert,
and each waits for the other's gap (one call in seven, six at a time
on MariaDB 12.3.4), and MariaDB answers a locking read of a row
changed since with an error. SequelStore asks for READ COMMITTED
there.

On an SQLite file one writer waits for another in SQLite's code, and the
wait Sequel sets (`busy_timeout`) holds Ruby's lock: where the writer
waited for is a thread of the same process, it cannot reach its commit,
the whole process stands still for the timeout, and the one waiting is
refused. So sesam sets the driver's other wait (`busy_handler_timeout=`,
`Sesam::SqliteWait`), on the application's own connections, since one of
its writes waiting for one of sesam's would freeze both the same. Setting
it is preferred to a lock of sesam's before each transaction, which the
application's own writes would not take, and to a line in the guide, which
one who has not read it finds out about in production. A driver whose wait
an interrupt leaves broken (before sqlite3 2.10.2) is refused, not used
with the old wait.

The web layer is shared, and knows no framework: `require
"sesam/web"` loads Rack alone, and its Endpoint answers sesam's own
routes from a Rack env (`Endpoint#call`), matched by one table
(`Web::TABLE`); a front (`Web::SinatraExtension`,
`Web::RackMiddleware`, `Web::RodaPlugin`) puts it in front of the
application. What the application's own routes wrote of their Output
reaches its answer at one place in each front, its instance
dispatch, by one method (`Output#applied!`), so that no front writes
an Output its own way (the rule is under the refusal, below).
What the application gives sesam is
three objects, the same for every front: its Settings, its hooks (an
instance of a subclass of `Web::Hooks`) and its renderer (a
`Web::Replies`). Hooks are an object rather than methods of the
application's, so that no front has a hook shape of its own, nor a
checker, nor a way to rebuild an application on the outbox: a hook
takes the request's Context (its Rack request, the Settings, its
Api) and runs as the hooks object, which every request shares and
the Endpoint freezes, so that it holds no request's state. The cost
is that a hook no longer runs as the application: its settings and
helpers are the hooks object's own data. An application's own methods
are its own: one named `answer` is not taken for sesam's renderer
because of its name. An API with its own envelope declares it (a
Replies, its `answer` and `refusal` returning the media type and the
body), and keeps it on sesam's routes; sesam sets the status and the
other headers, so that no renderer can change what a refusal answers
with. The route paths are fixed: a front and a schema describe them,
and a prefix is where the application mounts its API.

The three are checked whole once, at boot, by the constructor of the
`Web::Endpoint` they make, which config.ru builds as it wires the
front (`SinatraExtension.bind` last, `use(Web::RackMiddleware,
settings:)` as the stack is built, `plugin Web::RodaPlugin` before
the class is frozen): a check made by each request would find a
hook misspelt or missing only on the route calling it, perhaps a
recovery link asked for months later, off the request, on the
outbox. An Endpoint cannot exist unchecked, it is frozen with what it
checked, and every `Web::Request` is made by one, so that nothing is
read again from a setting that might answer otherwise. A hook is the
application's own by the method's owner, not by its name: every hook
is defined (`Web::Hooks` holds the defaults), so whether one is
defined says nothing, while the owner tells a default apart from a
subclass, a module or a singleton alike, without calling the hook. A
public method that is no hook is refused (a hook misspelt would leave
the default answering), and a notify of the application's takes `**`,
so that what a route tells never fails it on a worker. What the
settings need of the hooks is checked both ways: a hook a setting
needs left at its default does nothing (no link handed, no code sent),
and one no setting asks never runs; either is a configuration
silently other than it reads, refused as an unknown setting is.
Bound, a Sinatra class holds its Endpoint in an instance variable of
its own rather than a Sinatra setting, which a subclass would inherit
unchecked, and a Roda class alike rather than in its opts; a request
of a class holding none fails, so that an application sesam never
checked is never served. A RackMiddleware holds its own, made with
it.

A refusal is sesam's answer whole in every front, on the
application's own routes too (the gate's 401 and 403, a Refused its
route raises): its status, headers and `Cache-Control: no-store`
are Output#answer's, in place of whatever the route had written, so
that what a refusal says and what a cache may keep of it never
depends on the framework. It carries only the writes it owns, the
headers and cookies the refusal itself sets (the gate's
`WWW-Authenticate`, the limits' `Retry-After`, a ceremony's cookie
dropped: `Output#kept_headers`, `#kept_cookie`), which travel on the
Refused itself (`Refused#owned`, claimed from the Output as it is
raised), and its answer is an Output of its own
(`Request#refused`): no other write of the request reaches it, made
before the refusal or after it, and none it owns is lost to a filter
taking its own writes back. A sign-in an application made before a
`user!` that refuses would else set its session cookie on a 403, a
refusal answers what it says, not what the application had begun to
say, and one the application rescued lends no header to the next.
A refusal's own cleanup, made once it was
raised (a ceremony spent alone, its cookie dropped), is its own too
(`Request#cleaned`). One contract suite builds the same small
application on each front and asks the same answers of all three
(test/front_contract.rb). An exception that is no Refused is not
sesam's to answer, and goes where the front stands: out of the
middleware on Sinatra and bare Rack, to the server or what wraps
it; to the application's error_handler on Roda, whose plugin runs
inside Roda's main route rather than in front of the application.
Roda's after hooks run outside that main route, over sesam's answers
too, and change none of them: the plugin keeps each answer it makes
(a route's, a refusal's) as it made it, and that one, not the one
the hooks changed in place, is what Roda's dispatch returns, as
sesam's middleware returns its own past Sinatra's after filters.
What a request wrote of the application's own answer is written over
it there too, once every after hook ran, as Sinatra's dispatch writes
it past its filters: no hook undoes a write, and one a hook makes
through `r.sesam` reaches the client. An exception error_handler
answers takes what was written before it, and what the handler
writes itself reaches its answer. A Refused one raises (a
`class_level_routing` route among them)
is answered as sesam's refusal in place of error_handler's handling;
a HEAD sesam answers has an empty body that is no empty Array, which
`status_handler` and `class_level_routing` take for an answer not
given and replace, its headers and status with it; and the Request
that answered one of sesam's routes is the one an after hook's
`r.sesam` reaches, one Api through the whole dispatch.

What sesam keeps of a request (the caller the gate admitted, the
body read once) is a `Web::Request` in its env, never an instance
variable of the application's, whose instance variables are its own.
It is kept for the application whose front made it (a Sinatra
class, by the middleware in front of it; a Roda instance): two
applications seeing one env (Rack::Cascade, one used as a
middleware) never share one: the second is a second dispatch of the
request, refused (below), rather than taking the first's admission.
The application calls sesam through the request's `Web::Api` (in
Sinatra, its one helper, `sesam`), each method handed to that
Request; sesam's routes call the Request directly, so that a method
of the application's changes no route of sesam's.

sesam's routes run the gate themselves (`Request#run`): the check of
the page's origin, then the caller admitted unless the route is open
to all, each once a request (`Web::Gate` does the checking). Every
other request is the application's, and every front admits it
before the application runs (Sinatra's `Mounted`, the middleware
registering mounts; Rack's `Gated`; Roda's main route): the gate is
no filter an application writes, so that none can forget it, order
it after one of its own, or leave a route, a filter or a static file
ungated. The cost, accepted, is that nothing behind a front is open
to all: a page that must answer a caller not signed in (a recovery
link's landing page) is another application, mounted beside it in
config.ru (`map`), which sesam does not gate.

sesam's routes are answered in front of the application, as Rack
middleware, rather than drawn as routes of each framework's: one
table (`Web::RouteTable`) serves the dispatch, the gate's openness
and no-store in every front alike, so that a path is sesam's by the
same rule under Sinatra, Rack or Roda, exactly (no trailing slash
that one framework forgives), a HEAD as its GET. The cost, accepted,
is that the application's filters no longer run around sesam's
routes: what sesam answers is sesam's whole, its headers and
no-store set last, never seen by an after filter of the
application's. In Sinatra the middleware is mounted with `use`, and
given the class being built rather than the one registering
(`SinatraExtension::Mounting`): a subclass inherits its parent's
middleware, and would else be served by its parent's Endpoint. The
middleware answers its own routes and admits the others, and writes
none of the application's: the writes reach the answer in the
instance's dispatch (Sinatra's `call!`, overridden by `Refusing`,
past every filter and error block), where a Refused raised in a
route, a filter or a block is answered as sesam's refusal too, and
the middleware gives that answer as made, whatever a middleware
between made of it (`Output#restored`). The rule is the same in
every front. A normal end of the dispatch (a return, a halt, a
redirect, an error block or `error_handler` that completes) keeps
the writes, and any exception leaving it drops them
(`Output#dropped!`), the 500 of a middleware rescuing it with no
session cookie of a sign-in made before it; a filter or a hook that
raises takes back its own alone (`Output#undone!`), its writes and
those waiting for a commit marked in one sequence (`Output#mark`), so
that a sign-in made before it, its cookie waiting, is not its own. It
is one place
because the design that applied them at several points (the
middleware's end, a filter, an after hook) missed a path at each. It
is the instance dispatch, not the middleware's end, so that a write
is judged by how the dispatch ended, before a middleware or the
server can make of an exception an answer that would carry it. And
it is the request's one dispatch: a request is dispatched once,
through one front (`Web::Dispatched`). The outermost front records
the dispatch in the env before any middleware of its own runs, so
that every copy of the env shares the record, and any second front
or instance dispatch of the request (a Sinatra route's `call(env)`,
a Roda class called from its route, one sesam application mounted in
another's, a middleware retrying) is AnswerError before it runs,
raised again where the outermost ends; its Api used past it
(`Request#live!`) is AnswerError too. Supporting nested dispatches
(the inner answer handed to the outer route, the outer applying the
writes) was tried for three rounds, and each found another path
where the inner refusal or the outer writes reached the wrong answer
(a mark on a copy of the env, a filter over the inner refusal, a
route run twice): one dispatch has no such path, and an application
that needs two mounts them side by side (`map`). A class registering
sesam over a parent that did is one dispatch, the same instance's
nested `call!` run as it is. The NotFound Sinatra raises
itself for a request no route answers is its normal end, as Roda's
unmatched 404 is, not an exception of the application's; on bare
Rack an exception leaving the application drops the writes
explicitly, and a bodiless answer's body is closed before they are
applied.

What the application's code makes sesam unable to answer (a
renderer writing through its Context, a refusal raised while one is
rendered, or by the close of a body sesam discards, a request
dispatched again) is
`Web::AnswerError`, a programming error leaving the front as any
exception does, rather than a case each front handles its own way:
each such case handled was another path to get wrong, and an answer
sesam half made is worse than none. The Output is sealed while a
renderer runs, and every body sesam discards is closed through one
method (`Output#closed!`), once; the seal is asked where a write is
scheduled too (`Output#writable!`: a sign-in's cookie waits for a
commit, past it). That cookie waits for the commit
(`Output#committed`) so that a transaction, or a savepoint, rolled
back before the answer is made gives no session (`Store#after_rollback`
takes it back), but one still open as the answer is made can only be
an application's transaction around the request, which commits once
the answer is made: the cookie goes to that answer, never left
pending, and a rollback of it past the answer cannot take it back
(docs/fronts.md lists it among the limits).
Where a refusal sesam made meets an
exception past it (an after filter or hook raising), the refusal
stands where the front can keep it at no cost (Sinatra ignores the
filter's exception, Roda's plugin answers its kept answer and logs
the exception, whatever error_handler rescues), and a refusal past it
is answered in its place; docs/fronts.md lists the limits.
The route sets and the request's
collaborators are plain objects (`Web::Part`), so that what they
name is never a method of the application's.

The application's name (`app`) names what a client sees of it: the
realm of a 401, the header listing the ways in, the env key of its
own requests; the cookies' names are the Session's.

## A refusal raises, and a write states its origin

A refusal is an exception (`Refused`), not Sinatra's `halt`: a halt is
a throw, and a store commits a transaction a throw leaves, so an
invitation spent inside one would stay spent behind a 422. sesam
raises its own and never calls the application to refuse: a method
of the application's that returned instead of raising would let the
refused caller through, so rendering (`refusal`) is all the
application changes. It is no framework's error class, the shared
layer knowing none: each front catches it before its framework
handles an exception (to Sinatra a server error, dumped on the
server's output and, in development, shown as an exception page in
place of the refusal), and answers it as sesam's refusal, at its own
status. In Sinatra that is a narrow override of `handle_exception!`
for a Refused alone, read against Sinatra 4.2, which a test pins.

For the same reason the application's own code run inside a
transaction of sesam's (a change's block, a hook) returns, and a halt
or a redirect out of it is an error (Holding#returned). Kept as the
store would keep it, the write stays while what follows it in the
change does not run: the recovery links still open, `changed` and the
notice never told, and, where the halt was meant as a refusal, the
token spent. Rolling back in silence would answer the redirect for a
change nobody kept. The error is raised in place of the throw, so
that the mistake is met the first time the route is tried. It undoes
the store's transaction alone: a database of the application's own,
another connection's, keeps what the block wrote there.

A browser posts `text/plain` to any site without asking, and can make
it a JSON text: so a body is JSON only when it says so (415 else), the
kind a foreign page can send only after a preflight it does not pass.
A body that says no type at all is sent without a preflight too, so
it is taken only empty. Read once, the body is kept on the request,
so that the application reading it first leaves sesam the same
object rather than a drained stream. And a write a browser makes for
another origin's page is refused before anything else. Cookies are
no defence for the LAN, which shows no credential for SameSite to
withhold, nor JSON for an application's own HTML forms: what decides
is where the browser says the page is. Its headers are the browser's,
not the page's. `Sec-Fetch-Site` is its own verdict, trusted where
given, but it comes over https only, and the LAN is mostly plain
http; there `Origin` is weighed, whole (scheme, host, port), against
the origins the request itself carries
(Host, the host a proxy forwarded, at the scheme it came by) and the
passkeys' origin, which stays right when a proxy renames the Host.
Whole, because another port of the same host is same-site, which the
browser's verdict refuses: the fallback is no laxer than the header.
The forwarded names are read from any peer, not only a trusted proxy,
since a page cannot write them without a preflight; the port is the
one each name writes, never Rack's, which reads a client's port out
of a Forwarded `for`. No list of the application's names is kept, and no
form token: one bound to the peer address is a constant behind a
proxy or a socket, and a page that hands it out hands it to anyone.
`same-site` is refused too: a sibling under the same domain is
another application. A browser that sends neither header (none
current) passes, as a program does. A GET asking an upgrade is
checked as a write: the browser opens a WebSocket for any page, with
no preflight and with its cookies, and what is written comes after
the handshake, where no gate is. `Connection` is not asked for beside
`Upgrade`, since a proxy rewrites it: a check needing both would pass
the handshake a proxy had changed.

## What is said: a code, the English beside it

A page reading sesam's refusals in another language must not match on
the English: a sentence reworded upstream turns its translation back
into English, silently, and a value set in the sentence cannot move to
where another language puts it. So every refusal a person may read is
a code with named values, and the English only its default rendering.
The codes are one frozen table, `MESSAGES`, in the core rather than in
the routes, since the core says some of them (a password's rules, an
administrator's mistakes): an application tests its own table against
it, and sesam's suite checks that every code said is in it and every
one in it is said. A Message is checked where it is made, so a code
mistyped or a value forgotten is sesam's bug at once, not a blank in
someone's translation later.

sesam keeps no other language and no locale: a table per language
would be sesam choosing the application's words, and a gem for it a
dependency for a household's few sentences. The application's
`refusal` is handed the Refused and its Message, never a String,
because both known applications render refusals their own way, and
a check that lived only in sesam's default would never run for them;
the routes make the Message first (`Web::Request#refuse`, which the
application's `sesam.refuse` hands its calls to), which no
application replaces.

## Signing in by an address

A user is their name, and an address is the application's to know: a
password sign-in takes one through the hook a recovery link asks
(`named`), so that the two never disagree on whose it is. It is off
unless said (`sign_in_named`), though the hook be there: a link goes to
its user's own mailbox, whoever asked, where a sign-in has the hook
decide whose password is checked, inline, its failure everyone's.

It is asked for a login too, and the users read as often whoever is
found, so that no time says who has an account. A try is counted by the
text typed, before anyone is looked up. Counted under the user it names,
a login locked on purpose would answer 429 to that user's address and
403 to any other's, a hit costing the asker nothing: whose an address
is, and for a login guessed from it, whether it has an account. The
price is one user tried by each text that names them, which the client's
own count bounds, and an address still locked in one place once a link
is spent, where the login is not.

## Passwords another keeps

A directory's passwords are asked by a hook, not read through a store of
sesam's over LDAP: a store holds eight tables in transactions, which a
directory has not, and a hook needs no LDAP library here. It answers by
three words rather than true or false, since a directory that is down
says neither: read as wrong, an outage would count as failures and lock
everyone out. It is the whole application's (`passwords`), not a user's:
a user with one here and one there would be let in by whichever is
forgotten.

It is asked of a name nobody has too, which keeps the time taken from
saying who has an account. A user is let in as read before it answered,
so that sessions ended while the directory was slow end this one as well,
and read again after: one locked meanwhile is refused, and one the hook
added is found.

## A user locked

Kept out, a user would else have to lose what they hold: a password
removed, passkeys withdrawn, and an invitation to begin again. A lock is
one moment on their row, and every way in reads its user through one
place (`Identity.admitted`), which answers no one for a row locked: each
then refuses as it does a wrong proof, with nothing of its own to
forget. No answer says there is a lock, since to who guesses, it would
say that the password was right.

What was given out ends for good, by the generations it was given under,
drawn anew as they are locked and again as they are unlocked, and the
invitations with it: a lock is often for a mailbox or a device
in other hands, whose links and sessions must not open once the user is
let in again.

## What users held before: an optional require

An application with users already would else write into sesam's tables,
which a later version may change. `Sesam::Import` takes what is kept, a
hash and a digest, never a secret in clear, and refuses what sesam could
not check: kept, it would be a password that never matches, found at the
user's next sign-in. It is apart from Users, since `password!` holds a
new password to its length and an import cannot: the calls serving an
application each day take no hash. What is there already is left, so
that an import may be run again and undoes no change.

## The command is the application's

Four applications had each written a command for their users, each
missing some of it. sesam has it once, as a class (`Sesam::CLI`), not as
a program: where the users are, what a link is, who mails it and what an
audit keeps are the application's, and a program of sesam's would ask
for them all in a file of its own. It is loaded only where asked for.

The invitation is kept, then handed over, as a recovery link is: mailed
within the transaction, it would hold the store's lock for as long as a
mail server takes. One not handed over is withdrawn, and a user just
added stays, being no one's mistake, unless the application says that an
address refused is one (`undelivered`): the user then goes in one
transaction with their invitation, and only while it is there still,
since a mail that failed late may have been read. A change is told
inside its transaction (`changed`), so that an audit misses none and
says none that was not kept.

sesam's commands say what a word is (a name, a secret, nothing there)
and answer their data apart from their text: colours, tables and JSON
are then each decided in one place, which an application replaces. An
error under --json is text unless the application says its form
(`json_error`): what a program reads there is a promise the
application makes, with its other commands. And a class below sesam's
shares its names: one that hid a helper would have sesam's commands
call the application's, so a name taken is refused as the command is
made, but for the hooks and the commands themselves.

## Recovery: an invitation, asked for or given

A forgotten password or a lost device is answered by an invitation,
as a first sign-in is; nothing else sets a way in (a session given on
a user's behalf is marked and changes none). By default only
the application gives one (sesam has no mail): asking from the
sign-in screen (`recovery`) is off, since a route that takes a name or
an address is one more door, and answering it differently for a name
that exists would tell who does. Turned off, it refuses the links it
mailed while on as well, at each request (a check, a challenge, a
spend), and does not revoke them: binding opens no store, since a
deletion at boot is one process's one act, which a rolling restart
leaves undone for links mailed meanwhile and which would delete the
live links of another application sharing the store. An unexpired
link therefore opens again if recovery returns within its lasts (at
most a day), and while it is open it blocks a new ask. To revoke
them, once every process serves with recovery off and their outboxes
have drained, run `settings.with_users(&:revoke_recovery_links!)`
(every recovery link of the store, an administrator's invitation
kept). It answers the same in every case,
in the same time too, by the same work: the request checks the shape
and counts the address, and the outbox's workers do the rest after
the answer, since looking a name up and mailing it take long and
happen only for a user who exists; the hooks it calls then run off
the request's thread. It makes an invitation only for a user the
application can reach (an invitation withdraws the one still open,
which asking for nobody must not do), and none while the user holds
an open invitation an administrator gave them: asking for a link must
not withdraw what an administrator issued, often for what the mailbox
cannot answer, nor tell that one is open. It makes none either while
a recovery link mailed the user is still open: their mailbox holds
one that works; that check too is made in the transaction that
issues, so that of two asks at once on two workers the second issues
nothing rather than withdraw the link the first just mailed. It is
counted by address and, silently, by name and the address asking, a
few a window and ten a day, then by name alone, thirty a day (the
counters the Settings'), so that waiting out each window still does
not mail someone without end. The counts by name move only when a link is
mailed (made and handed over), never for an ask over an open one nor
for a link withdrawn, which mailed nothing: a mailer failing three
times would otherwise hold the user's recovery back for the window,
ten times for the day. Counted per ask, a stranger asking all day
would spend the day's links over one open link; counted per link,
they cause one mail a link's life. Counted by name alone, that is
enough to lock the user out: a stranger asking each time the last
link lapses spends the day's links, and the owner's own asks mail
nothing. So an address spends a share of its own, and the count by
name alone, which bounds the mail someone gets, is three times it.
It does not end the lockout, it prices it: a stranger with many
addresses (an IPv6 subscriber holds many /64s) can still spend the
thirty, and the user then waits out the day or asks an administrator.
No bound on a person's mail avoids that, a name being all an ask
gives. The address is the one the request was counted by, handed to
the outbox's work, which has no request of its own to read it from.
The invitation is kept in a short transaction and
handed over after it commits: no mail waits inside a transaction.
One whose hand-over does not return, failed or cut by the outbox's
timeout, or whose transaction fails after its commit (an
`after_commit` raising), is withdrawn, rather than left open for
nobody, where it would hold back the next ask until it lapses. A
mail cut may have gone out all the same: its link then no longer
works, and its user asks again, which is better than being locked
out of recovery for as long as the link lasts.

A reset follows the policy of whoever issued the invitation, which
the invitation records (`invites.recovery`): an administrator's
(`invitation`) or a recovery link's (`recovery`), each a Hash the
application writes out whole. Each says whether the user's other
sessions end (`sessions`) and whether the passkeys they had are
dropped (`passkeys`): kept, a lost phone still signs in after its
owner's reset; dropped, every device they still hold must register
again, and a passkey a thief added goes with them. Their API keys
(`keys`): an account recovered because something of its owner's
leaked should not go on answering to a key that leaked with it. The
password an invitation spent on a passkey leaves
(`password_on_passkey`): a password that leaked would otherwise
outlive the reset; one spent on a password replaces it anyway (the
resets run before the spend sets it). The guides drop it on a recovery
link too: whoever knows their password asks for no link, so one kept
would serve only someone else, and would hide a link spent by another
reader of the mailbox from an owner still signing in by it. An
administrator's invitation also says what becomes of the app (`totp`).

The two issuers are told apart because they answer different losses.
Dropping a way in on a recovery link would let the mailbox alone get
back in, the second factor stripped with it; keeping it on an
administrator's invitation would leave a lost phone to an
administrator's hand. An administrator's invitation is the answer to
a lost phone; a recovery link is the answer to a forgotten password.
Each issuer's sessions are its own too: an application may end every
session on an administrator's reset, which answers a theft, and keep
them on a link the user asked for themselves. An invitation kept
before the column could not say which it was, and reads as an
administrator's: a recovery link among them would strip the second
factor. The open ones are withdrawn on upgrade (migration 14, format
9), whatever ran before, at the cost of an administrator issuing them
again once.

A recovery link has no `totp` field, and says nothing of a passkey
asked second, because the only thing it proves is a mailbox. A
second factor is there for the day the password or the mailbox
falls into someone else's hands; a link that could drop it would
hand whoever reads the mail an account without it, the one loss
the factor exists to stop. So the field is not offered to be set
wrong: the mailbox keeps the app, its code is asked at the spend,
and a lost phone goes through an administrator, who can tell its
owner from a thief.

There are no defaults for the policies, though sesam has defaults
elsewhere, because no value suits every deployment and each one
is a loss someone chose. Keeping passkeys keeps a thief's; dropping
them makes every honest device register again; ending sessions
signs out a phone the owner still holds. A default would make that
choice silently, the same for an administrator's reset after a
theft and a link asked over a forgotten password, and an
application upgrading would inherit whatever the default became.
Written out, each field is where the application decides it, and
a field it cannot answer (keys where there are none) is refused
rather than left meaning nothing.

What a user holds of a kind the settings no longer declare is no
field of either policy, the settings having nothing to say of it, and
is still held: an app enrolled before totp was taken out of the
lists, passkeys from before `passkey:` was, API keys from before
`api_keys` was false. Left in place, it would come back the day the
kind is declared again, perhaps long after the reset meant to end it,
so an administrator's invitation drops it. A recovery link cannot:
dropping an app on the mailbox's word is what the link must never do,
and with no verifier left it cannot ask the app's code either, so it
is refused while its user holds one, and the administrator's
invitation is the way.

What a reset does not strip, its spend asks for: an app the reset
keeps is asked at the spend, its code beside the token, as a second
step asks it, else the mailbox alone would register a passkey that
signs in past the app. Its wrong codes are counted by the invitation,
not by the user's name as a sign-in's second step counts them:
whoever holds a link would otherwise lock its owner's sign-in; and
past a few within a window the invitation is withdrawn, as a mailed
code's token is spent. The count is the throttle's and lapses with its
window, unlike a mailed code's: a guesser who stops short of the last
gets as many again each window, for as long as the invitation lasts,
which is the rate a sign-in's second step gives. A kind says so
of itself (`Proof#guards_invitation?`): the app does; a passkey does
at a recovery link where `second` names it, a security key included;
a mailed code does not, being the mailbox again.

A mailbox never stands in for a factor its user holds. Where a second
step asks a passkey, signing in takes the password and the key; a
recovery link that set a password on the mailbox alone, or registered a
passkey, which signs in alone, would give whoever reads the mail an
account past the key. So a link spent on a password asks the key's
assertion, and a link adds no passkey beside one held. The cost is that
a lost key is not recovered by mail: as with a lost phone, an
administrator's invitation is the way, where its policy drops the
passkeys (one keeping them leaves the lost key asked), its issuer able
to tell the owner from a thief. Where no second step asks a passkey, a
passkey is a way in as the password is, and a link still replaces a lost
one. The assertion has a challenge and a field of its own, apart from
the registration a passkey spend carries, so that neither is taken for
the other; a refused one spends its challenge, as a ceremony's answer
does.

## Forwarded, not X-Forwarded-For

RFC 7239's header names each hop; a client can write only to the left
of what trusted proxies append, so the caller is the rightmost hop not
a trusted proxy. X-Forwarded-For never names the caller: an
application behind a proxy writing only that one must have the proxy
write Forwarded. It is read only to check Forwarded: a proxy writing
it may pass the client's own Forwarded through, so where the two name
different callers, or it comes alone, Forwarded may be the client's;
and a peer no proxy sending either is an undeclared proxy or a client
writing them. Such a conflict withholds the LAN, and it leaves the
client failures are counted by unknown: counted under a caller the
client may have written, a guesser would take a fresh count each try.
So what counts an address answers 400 before it counts or checks
anything, and a credential, which counts none, still admits. One
reading of the headers gives the client and the conflict both, so
that the LAN verdict and the count cannot read them apart.
The header is read as the RFC writes it, quoted-strings whole: a
client's comma inside quotes must not make it a hop of its own, and
an element that does not parse names no address, which stops a walk
rather than guessing where its hops end.

A proxy sesam was not told of looks like a client, and its address
stands for everyone behind it: one stranger's failures refuse them all.
Nothing at run time tells the two apart for certain, a client being
free to write the headers a proxy would, so the question is put at
boot: `proxies` is said wherever an address is counted or admitted (a
session, a LAN), `[]` being the answer that there is none, never a
default nobody chose.

A trusted network is a set of addresses, but a link-local one
(`fe80::/10`) is a set on each interface: `fe80::1` is one machine on
`em0` and another on `em1`. So an entry of `lan` or `proxies` there
names its interface and matches it alone, and one naming none is
refused rather than read as every link: a proxy's address taken by a
neighbour on another interface would let it name any caller it likes.

## Throttling: never by name alone

Counting failures by name alone would let anyone knowing a name lock
its owner out from anywhere; the keys are the caller's to build (a
name with an address, an address). sesam's are built in one place
(Web::ThrottleKeys), one method a key's shape, and a prefix forgotten
from every address is the same method's with no address: a key spelled
twice could drift from the prefix meant to clear it. An IPv6 address
counts as its /64: a subscriber is given one whole and picks a source
address in it at will, so counting the address alone would give a
guesser a fresh count at every try. In memory: for an application in
one process, a restart costs a guesser one window; N processes
multiply every limit by N. The counters (the throttle, and the day's
count of links mailed a name) are settings, so an application served
by several gives them one they share (SharedThrottle).

That one is a file, not a table of the store. A count is no part of the
change it guards: a refusal rolls the change back and must leave the
count, and on SQLite the change holds the lock a count written beside it
would wait for. A table would also cost a write to the database for each
sign-in page shown, on a JsonStore the whole document written anew. The
file is a journal that each process follows, its counts in its own
memory: a call reads what the others added, not the whole. Memory shared
by a fork (Ruby's IO::Buffer, experimental in 3.4) was the other way: it
reaches only the processes forked once it is made, so that an application
loaded by each worker would count apart and say nothing of it. What the
file does not do is count for several machines, whose clocks differ: an
application served by several gives a counter of its own.

Only keys with failures in the window are kept, so a flood of lookups
costs nothing;
the stale ones are swept when there are many, and the next sweep waits
for twice the keys left, so that keys still counting cost each failure
a few steps, not a walk of them all.

A passkey sign-in names no one until its answer verifies, so it is
counted by address alone, as a password's address count is, and
before the answer is checked: a refused assertion spends its
challenge in the store (on JsonStore, a rewrite of the whole file),
and one past the limit must spend nothing. Challenges are counted by
address too, under a looser limit, since a page showing the sign-in
asks one each time and most are never answered.

A try is counted before it is checked, in the same step as the limit
is looked at, and taken back once it held: checked first and counted
after, tries sent at once would all pass the check before any was
counted, and a guesser would get as many as it sends together. A
refusal on the way (a proof not given) takes its count back too.

A proof of who the caller is forgets their name's failures, so that
the person who fumbled a password and then reset it is not refused
with the new one. A password or a passkey forgets them from that
address only: a user signing in often would otherwise lift a guesser
elsewhere past the limit. A spent invitation forgets them from every
address, since the link is mailed and often opened on another device,
and it is forgotten after the spend is kept, the throttle not being
part of the transaction. The name forgotten is always the server's
(the invitation's user, the passkey's owner, the session's), never
one the body gives. A guesser blocked on a name then sees 403 again
once its owner resets, and learns that much.

A second proof is the one exception: its failures are counted by name
alone too, besides name and address, and a password does not forget
them. Only who holds the first proof reaches it, so the owner is the
one a stranger cannot lock out; and the password, which that holder
has, must not reset the count of guesses at the second. At a
confirmation it is not: a session left open or a key reaches one, so
there its failures are counted by name and address only, and no holder
of either locks the owner out elsewhere. The count by name is looked
at there all the same (Limits#bounded), since a confirmation by an app
or a passkey is one more guess at the proofs a second step guesses at:
whoever holds the password and spent the five would else go on at a
confirmation. So they can hold up the owner's confirmations by either
for the window, from every session, the app's removal among them,
never those by the password. Where no second step is asked
(`confirm_only`), nothing feeds that count, and who holds the password gets
five guesses for each address they have: accepted, since a count by name
fed by confirmations would let any session or key left somewhere hold the
owner up. A confirmation's own failures are under a
count of their own, each kind apart, never the second step's of a
sign-in, so that the owner's own slips at a confirmation do not hold
up their next sign-in from that address. They are counted by the
credential that asks too, a session by its moment and a key as one,
and by the kind of proof, never by name alone: whoever holds one
session or key left somewhere gets five guesses a window at each kind,
however many addresses they send them from, while the owner's other
sessions are not held up. A right proof forgets its own kind's counts,
by the credential and by name and address: only the owner gives one,
so a slip before it locks them out of nothing. It forgets no other
kind's: a right password proves nothing of the app's code, which
guards what the password alone must not reach, nor a right code
anything of the password. Only a password forgets the name's failures
from that address too, as a sign-in by it does.

By default a confirmation asks a user who has a password for it, or
a passkey of theirs, not their app's code; the app confirms a user
with no password, beside their passkey: the app gives way to a
password alone (Proof#preferred?), a preference of the password's,
not of every way in. Removing the app is the exception
(`confirm_by` is told the change's kind): it asks the app's
own code, since the password is the first proof, and whoever guessed
it must not take off the second one it guards; a lost device is an
administrator's invitation. And no way in is changed by a key, the
password given or not: a key is a script's credential, often stored
where the user's session is not, and one left somewhere must not
move the account's way back in (403 `session_required`).

A user makes their own keys only where the application says so
(`own_keys`), apart from `api_keys`: keys an administrator hands out are
a policy, which an upgrade must not turn into everyone's. A key made is
confirmed though it opens nothing its user cannot already do: it
outlives the session that made it and every session ended, so a browser
left open would leave one behind for good. The list is a session's too,
where a key may list the passkeys: a key found would otherwise say what
others there are to look for. Without the setting the three paths are the
application's (`Web::Route`'s `under`), not a 404 of sesam's as a kind
not offered is: an application may have a `/keys` of its own from before
sesam had one, and an upgrade must not take it over.

A first proof waiting for its second is a token, not a session nor a
cookie: it signs nothing in, it lasts minutes, it is spent once, and
the user's sessions ended end it; the passkey ceremony of the second
keeps its cookie for its own challenge. Nothing is stored for it.

A TOTP secret is the one secret sesam keeps that it must read back:
the code is computed from it, so it cannot be a digest as a password
or a key is. It is sealed (AES-256-GCM) under a key derived from one
the application gives TOTP alone, with the user's name bound in, so
that a copy of the store opens nothing and a row moved to another
user opens for no one; rotating the session's secret leaves every
enrolment as it was. Rotating TOTP's own is giving the previous key
after the current one (`Sesam::Seal`): a sealed value names its key
by an id derived from it, so it opens under that key without trying
each, and the code that succeeds seals it again under the current
one, so the store moves to the new key as its users sign in, with no
migration (which could not reseal: it holds no key). Only that
format (v2) is read: no store holds a value of an earlier one, TOTP
never having been in a release before it. It is written on OpenSSL
rather than a gem: a
score of lines against a dependency the owner would have to install.
Each step accepted is kept, and none of it or before it counts again,
at a sign-in or a confirmation alike: a code seen over a shoulder is
spent once it has served.

A code sent by mail is signed, not stored, as every other token is:
its token carries the code's digest under a key of sesam's, never the
code, so that whoever holds the token cannot find the code offline;
it is made for one purpose, a sign-in or a confirmation, and serves
once. A sign-in's carries the digest of the pending token it was
asked with, and completes that pending sign-in alone: the code is
the second proof of one first proof, not of any that names the same
user. Its guesses are counted by the throttle, under the token's digest
(a count may be kept in a file, where the token itself would be one to
present), but the last of them spends its token in the store, as a use
would: six digits allow a million codes, and a count a restart forgets,
or a window shorter than the code's life lets lapse, would give a
guesser five more each time.
The throttle is therefore refused where a list names code and its
window is shorter than a code lives. sesam sends nothing and keeps
no address: the application hands the code over, and says when one
is asked at all, since a mailbox is the way back in for an account
that recovers by mail.

## Examples, run by the gate

examples/ holds small runnable applications, one for each thing an
application sets up: passwords alone, passkeys, an authenticator app,
recovery links, a LAN and keys behind a proxy, a confirmed change of
a mail address, and the minimal one again on bare Rack and on Roda
(examples/rack, examples/roda). The suite boots each from its
config.ru, as rackup
would, and walks its main path (test/examples_test.rb): an example
that drifts from sesam is a red gate, where a sample in a README only
rots. README keeps its short samples and points to the examples, and
a sample it says an example runs whole is checked against it, line by
line. The examples use only what README and docs/ document and name
nobody's deployment; they are not shipped, the gemspec packing lib/
alone. What they set up alike, a store and secrets whose fallback
serves an example alone, is examples/support.rb, so that each
example's own files hold what it shows. A fallback is opt-in: only
SESAM_EXAMPLE=1 lets an example start on one, and without it every
example refuses to boot, naming what to set, whatever RACK_ENV or
APP_ENV says. An example is copied into projects whose environment is
called anything, staging or Production as well as production; a refusal
keyed to one spelling of production lets every other start on secrets
anyone reading the tree knows. The store is opt-in alike: a database at
SESAM_DATABASE_URL or a JsonStore at SESAM_STORE_PATH, and one emptied
at each boot only under SESAM_EXAMPLE=1, since a deployment on it would
forget at a restart every password and key its users set. Every example
names the hosts it answers (host_authorization, APP_URL's host or the
deployment's own; on Rack and Roda, which check none, Rack::Protection's
HostAuthorization in front): a copy reaches production, where Sinatra
permits every host unless told. Every Sinatra example turns Sinatra's
JsonCsrf off: it would answer sesam's own 403 `cross_origin`, which
same_origin! already gives, as a text/plain Forbidden.
