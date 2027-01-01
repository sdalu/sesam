# Users

Back to the [README](../README.md).

## The calls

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
# lasts a day by default and at most a day (ArgumentError past it).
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
users.key_for(key)     # its Key: id, user, label, created_at
users.key_identity(key)  # her Identity: key, row, key again, unlocked
users.address!("alice", "192.0.2.7")   # a LAN caller named, not proved
users.address!("alice", "fe80::aa%em0")  # link-local: its interface too
users.gens("alice")                    # => Gens(sessions, given, ways)
users.end_sessions!("alice")           # her sessions and tokens end
users.end_given!("alice")              # what others hold for her ends
users.lock!("alice")                   # kept out by every way in
users.locked?("alice")                 # => true
users.unlock!("alice")                 # let in again
users.remove("alice")                  # their ways in go with them
Sesam::Passkeys.new(store).clear("bob")  # a lost device: every passkey
```

## Stores

Users and Passkeys take a store, never a database given bare (an
`Error` naming `SequelStore`). Both stores answer `all`, `first`,
`locked`, `count`, `insert`, `claim`, `update`, `delete`,
`delete_before`, `transaction`, `rollback!`, `in_transaction?`,
`after_commit` and `after_rollback` alike (lib/sesam/store.rb). A
store of the application's own answers them too: Users and Passkeys
refuse one lacking any with an `Error` naming those it lacks.

### Transactions

A transaction opened inside another joins it, and a `rollback!`
anywhere in it undoes the whole, which answers nil. So does one inside
a transaction the application opened on its own Sequel database: that
one is undone, and answers nil.

A `rescue` of the application's around the `rollback!`, or on Sequel a
savepoint of its own, catches it, and the block around goes on,
but the transaction keeps nothing all the same: the store's own
(`store.transaction`) answers nil, whatever its block's value, and one
the application opened on its own database answers as Sequel has it,
its block's value.

`after_commit { }` runs its block:

- once the outermost transaction keeps its writes, never where it
  keeps none (nor where a Sequel savepoint it was registered in rolls
  back alone);
- at once outside one: the cookie and the notice a change gives wait
  there.

What waits for the end of a transaction of the store's
(`store.transaction`, every change of sesam's), asked of the same store
object, runs once it has ended
and the store is let go of, a database's connection given back:

- one may wait for another thread that calls the store, though the pool
  has one connection;
- all of them run, whatever one raises, and the first failure
  (a `StandardError` or a `ScriptError`) is raised once they have: the
  transaction is kept, or is not, all the same, and a hook of the
  application's failing takes no notice with it. That failure is the
  request's all the same: where nothing rescues it, its answer carries
  no cookie, and a user whose password was changed there signs in again,
  with the new one.

Inside a transaction the application opened on its own Sequel
(`DB.transaction`) or on another `SequelStore` of the same database (use
the one the Settings hold), and for a block given to Sequel itself
(`DB.after_commit`), they are Sequel's to run: in their order, the
connection still held, none after one that raises. Such a block waits
for no other thread that needs a connection: it hands the work over (a
queue, a job) and returns.

`after_rollback { }` runs its block where the transaction, or the
savepoint, it was registered in keeps nothing (a `rollback!`, an
exception); never on a commit, nor outside a transaction. What waited
for a commit (a sign-in's cookie) is taken back there.

A thread being killed (`Thread#kill`, or the process's exit for every
thread but the main one) runs its `ensure` clauses. A transaction
ending there keeps nothing, cut wherever it was; a write called outside
a transaction, one `insert` or `delete`, is kept: what an `ensure`
takes back is taken back.

### Keys and removal

Each store holds the keys of `Sesam::Store::KEYS` (a user's key
digest, an address, a passkey's id, one invitation per user...):
`insert` on a taken one raises `Sesam::Conflict`, `claim` answers
false and writes nothing. A store of the application's own answers
these calls too.

A user removed takes their keys, invitations, addresses and passkeys
along in Users itself, as a file has no foreign keys.

### The JSON store

`Sesam::JsonStore.new(path)` keeps the eight tables as one JSON
document in UTF-8, whatever the process's locale, made at the first
write (mode 0600; a rewrite keeps the file's mode and group, and its
owner when written by root). Its lock file `PATH.lock` is made at the
first use, with the document's mode and group (and its owner when made
by root), 0600 where there is no document yet, and is then left as it
is. A symlinked path is resolved once, so writes reach its target.

Two accounts share a document through a group both are members of:

- the document and `PATH.lock` are of that group, mode 0660: `chgrp`
  and `chmod` each once;
- the group may write the directory, where each write makes a new file.

A rewrite by an account that is no member of the document's group
cannot give it that group: the document is then left with no access for
a group at all, the other account shut out rather than the hashes open
to another group.

Each transaction reads the document fresh under an exclusive lock on
`PATH.lock`, and writes it whole only if something changed: to a
temporary file, synced, renamed over it, so an interrupted write
leaves the old one. A block left early (`return`, `break`, `throw`)
keeps its writes, as on Sequel; an exception keeps none. Text JSON
cannot hold (not UTF-8) is refused, an `Error`, nothing written.

Its `"sesam"` is the document's format, refused when newer than this
sesam's; an older one is upgraded to this sesam's and written back at
the first read, so that it is upgraded once, as a database is
migrated.

A process forked (`fork`) while a transaction is open, by a thread in
it or beside it, leaves it to its parent: the child holds none of its
lock and none of its writes, and its own calls are any process's. In
the transaction's own block, reached by a fork inside it, the child's
copy keeps nothing and runs no hook, and a call to the store is a
`Sesam::Error` until the block is left.

One process keeps one JsonStore per file: two on the same file, one
used inside the other's transaction, wait for each other forever. Its
limits are in the known shortfalls.

### Sequel and its migrations

On Sequel (`require "sesam/sequel"`), `Sesam.migrate` keeps its own
version (`sesam_schema`), apart from the application's migrations,
and refuses a database newer than this sesam.

At this sesam's version already, it reads the version and does nothing
more: an application's start then takes no lock. With a step to do, it
runs alone: several processes calling it at their start is fine, one
migrates and the others wait for it, then find nothing left to do.

- On SQLite, it and `SequelStore.new` have the database's connections wait
  for another writer without holding Ruby's lock
  (`busy_handler_timeout=`, for its `timeout:`, 5 seconds unless set):
  with SQLite's own wait, two threads writing at once stop the whole
  process for that long, then one is refused. It asks for the sqlite3 gem
  2.10.2 or later, an `Error` below. Call one of them before
  `db.freeze`, a frozen database taking it on the connections open alone,
  and before any other thread uses the database: a connection in use is
  passed over, until one of them is called again.
- It is never called inside a transaction: an `Error`, nothing
  changed, with a step to do or none.
- With a step to do, a database made with `servers:` (shards, or a
  primary and its read replicas) is an `Error`, nothing changed:
  migrate through a connection made without `servers:`, to the primary,
  each shard on its own. At this sesam's version already it passes, so
  an application on a primary and replicas calls it at its start all
  the same; the version is read from the primary (the `:default`
  server), a replica being possibly behind, and so is everything a
  SequelStore reads: a password just changed, a session just ended or
  a key just withdrawn passes nowhere.
- Users whose names must change first (below) are refused before any
  step.
- On SQLite it is one transaction, kept whole or not at all, holding
  the write lock from its start: another process waits for the
  connection's busy timeout (`timeout:`, 5 seconds unless set), then
  raises a `Sequel::DatabaseError`, nothing changed. Foreign keys are
  off on its connection meanwhile and set back after as they were;
  where they were on, a row of the application's naming an invitation a
  step deletes goes, or has its key's columns set, as that key's
  `ON DELETE` says (`CASCADE`, `SET NULL`, `SET DEFAULT`); where they
  were off, it stays as it is. Where they were on, a step leaving a row
  that names none (a key with `RESTRICT` or no action) is an `Error`
  naming the two tables, nothing changed: delete those rows, then
  migrate again (a row that named none before does not block). A
  foreign key of the application's that SQLite cannot check
  (naming columns no key or unique index holds) is a
  `Sequel::DatabaseError` there, "foreign key mismatch", nothing
  changed: mend that table, then migrate again.
- On SQLite, a table some steps make anew keeps what the application
  put on it: its triggers, and its indexes, partial or on an expression
  too. A trigger, a view, or an index partial or on an expression, naming
  a column a step drops stops the migration, a `Sequel::DatabaseError`
  or a `Sesam::Error`, nothing changed: the
  moments below version 3 (`created_at`, `expires_at`, `used_at`, made
  anew under the same name) and `sessions_since` and `given_since`
  (migration 10). Drop it, migrate, then make it again. An index on
  one of the last two themselves goes with the column. So does any
  trigger stop it, a `Sesam::Error`, where a table of the application's
  cascading from `invites` cascades back to itself.
- On SQLite, such a table does not keep a `CHECK` or a `COLLATE` of a
  column the application added to it, and a generated column becomes an
  ordinary one: the column and what it holds stay, the rest is gone,
  said by nothing. Put it back once migrated, or keep such a column in
  a table of the application's own.
- On SQLite, threads of one process calling it wait for each other, for
  as long as it takes. Another thread writing to the same file
  meanwhile waits for the connection's timeout, then is refused
  (`database is locked`). Migrate before serving.
- On PostgreSQL and MySQL it holds an advisory lock of sesam's own,
  waited for as long as it takes. Each step is a transaction on
  PostgreSQL, the ones done kept when a later one fails; on MySQL,
  whose DDL no transaction undoes, a step stopped half way is
  completed by the next run. MariaDB 12.3.4 took them from nothing and
  from several versions, three processes at once among them
  (2027-01-01); on another server try a migration on a copy first.
- On another database it is an `Error`, unless its Sequel adapter has
  `with_advisory_lock`.

After a run that failed, migrate again on a new database object: the
one it failed on may remember columns that were rolled back.

#### On MySQL and MariaDB

A SequelStore's transactions read what is committed (`READ COMMITTED`,
PostgreSQL's own level), whatever the server's default: at `REPEATABLE
READ` two users invited at once deadlock. The server's binary log, where
it keeps one, is then of rows (`binlog_format` `ROW` or `MIXED`, never
`STATEMENT`, under which it refuses the writes). A transaction the
application opens around sesam's calls has the level it is opened at:
give it the same (`db.transaction(isolation: :committed)`).

#### Under a server that forks

An SQLite database in memory is one process's: forked, a child finds it
closed. The workers of a server that forks share a database in a file.

A database connection is never used on both sides of a fork: SQLite's
is closed in the child, whose calls all fail (a 500), and PostgreSQL's
or MySQL's is one socket shared, the answers of one process read by
another. Puma forks its workers after it has loaded the application,
unless told otherwise, from two of them on (`workers N`,
`WEB_CONCURRENCY`), and a connection opened while it loads
(`Sesam.migrate`, a user added) is open at the fork. Close it there, in
`config/puma.rb`, and each worker opens its own at its first call:

```ruby
before_fork { DB.disconnect }
before_refork { DB.disconnect } # with fork_worker
```

`DB` being the application's Sequel database. Closing it as the last
step of the boot does as well for the first, or connecting in each
worker. A JsonStore needs none of it.

Failures are counted by each process apart unless they share a file
([Several processes](limits.md#several-processes)).

#### The tables

Its eight tables are `users` (`name`, `password`, `created_at`,
`name_key`, `sessions_gen`, `given_gen`, `ways_gen`, `locked_at`),
`user_keys`, `invites`, `user_addresses`, `passkeys`, `totps`, `spent` and
`user_sessions`, the first five made only where missing. The last stays
empty unless `own_sessions` is true.

`name_key` is the name in lower case, unique; the three generations
are 16 random base64url characters each, filled for every user when
migrated, as an enrolment's `id` is, where missing only: a run again
draws none anew, and signs nobody out. Two users whose names differ by
case alone are refused, an `Error` naming them, before any step: the
database is left as it was.

An invitation is one per user (unique): when migrated, a user's
several rows become the newest open one, else the newest.

#### The migrations

- The moments a user's sessions once ended by (`sessions_since`,
  `given_since`) are dropped (migration 10): generations alone end
  them.
- An invitation says whether recovery issued it (`recovery`,
  migration 11), those kept before an administrator's.
- Every open invitation not marked as recovery's is then withdrawn
  (migration 14), since a recovery link issued before 11 reads as an
  administrator's: once upgraded, an administrator issues the open
  invitations again, once.
- A store holding a user whose name `Users#add` would refuse now (not
  ASCII, or outside `Users::NAME`: an older sesam took U+212A KELVIN
  SIGN for k) is refused (migration 15), an `Error` naming each such
  name as `inspect` shows it, before any step, nothing changed: such a
  name is found by no key, so rename those users, then migrate again.

- A user says since when they are locked (`locked_at`, migration 16),
  none of those there. A column of the application's by that name that
  holds a value, or is no integer, is refused, an `Error`: rename it
  first. An empty integer one is taken for sesam's, as a run stopped half
  way leaves it: rename it before.
- The sessions users hold have a table, `user_sessions` (migration 17),
  empty until `own_sessions` is true. One of the application's by that name
  is refused, an `Error`: rename it first.
- A passkey says when it was last used (`used_at`, migration 18), null
  for each of those there until it is used again. A column of the
  application's by that name on `passkeys` is refused as `locked_at` is.

A JsonStore's document is upgraded alike, each of these steps, at its
first read.

#### Renaming a user

sesam renames no one. On either store, through the store:

```ruby
def rename(store, from, to)
    to = Sesam::Users.name!(to)
    store.transaction do
        row = store.first(:users, name: from)
        store.insert(:users, row.merge(name: to, name_key: to.downcase))
        %i[user_keys user_addresses invites].each do |table|
            store.update(table, { user: to }, user: from)
        end
        %i[passkeys totps user_sessions].each { store.delete(it, user: from) }
        yield if block_given?     # the application's own tables, moved
        store.delete(:users, name: from)
    end
end

rename(store, "alice", "alix")
```

The new row goes in before the old one goes: where foreign keys are
enforced, a row naming a user always finds one.

The sessions are deleted, their cookies saying the old name. So are the
passkeys and the app, never moved: both are bound to
the name they were set up under. A passkey answers with the old name's
handle, and its row, moved, would have its device refuse to register
again; an app's secret is sealed under the old name, and its row,
moved, would ask a code that is never right. So the user:

- signs in with their password, no app or passkey asked until they set
  theirs up again: a second step is off for them meanwhile;
- where a passkey was their only way in, has none left: send them an
  invitation (`users.invite("alix")`), which registers one; their
  device still offers the old passkey, which signs no one in, until
  they remove it there;
- keeps their API keys, their addresses and the invitation open.

A rename by case alone (`alice` to `Alice`) cannot put the new row in
beside the old: they share a `name_key`, which is unique, and the
store refuses it, a `Sesam::Conflict`, nothing changed. Go through a
third name:

```ruby
rename(store, "alice", "alice-renamed")
rename(store, "alice-renamed", "Alice")
```

A JsonStore whose document is refused at its first read, for the names
it holds ([The migrations](#the-migrations)), is edited by hand, the
application stopped: the same fields changed and the same rows
deleted, the user's row changed in place.

A database refused so is at an older version
(`db[:sesam_schema].get(:version)`), one refused for names differing by
case alone always below 9. `rename` runs on it, through a `SequelStore`
as it is, less what that version lacks:

- below version 17, `user_sessions`: the table is not there;
- below version 9, `name_key: to.downcase`: the key and the three
  generations are filled when it is migrated;
- below version 7, `totps`: there is no such table yet.

Nothing but this is asked of sesam on it before it is migrated: every
other call finds a user by `name_key`.

Anything else the application knows of a person (names, an email
address) goes in a table of its own keyed by `user`, a foreign key to
`users` cascading on delete, migrated after sesam's.

#### Columns and indexes

- A passkey's `public_key` is text where a String would be
  `varchar(255)` (MySQL), an RSA key being longer; SQLite's table is
  left as it is.
- A passkey's `label` may be null, and the labels sesam once wrote as
  `unnamed` become null when migrated.
- A passkey's `sign_count` is a 64-bit integer, WebAuthn's counter
  being unsigned 32-bit.
- A passkey's `used_at` may be null: it was not used since it was
  registered, or since the column was made.
- `user_keys` and `passkeys` are indexed on `user` (one index of the
  application's there already is kept, and no second made);
  `invites` by its unique key on `user` alone (`invites_user_key`),
  one invitation per user.

#### Moments

Every moment (`created_at`, an invitation's `expires_at` and
`used_at`, a passkey's `used_at`) is an integer, milliseconds since the
epoch, read the same whatever Sequel timezone a process sets; sesam's
objects give it back as a `Time`, and its answers as ISO 8601
(`2026-11-17T13:50:46.640+01:00`).

Migrating a database whose moments were times reads each as the
migrating process does: run it with the Sequel timezone they were
written with, and on SQLite 3.35 or later.

## Names

A name is refused when a user's differs from it by case alone, and a
`reserved` one (strings or symbols) whatever its case. A name is
ASCII letters, digits and `_ . -`, from a letter or a digit, 48 at most
(a UUID fits, its dashes with it), which is what makes its case one
rule in every language, and it is found whatever its case:

- `named` gives the spelling kept;
- a sign-in is under it;
- a passkey is registered and kept under it
  (`Passkey#registration_for`, `Passkeys#add`);
- an app is enrolled under it alone: its secret is sealed for the name
  `Totp#seal` is given, so `Totps#enrol` raises a `Totps::Error` for
  any other spelling, naming the one kept (`Users#named` gives it);
- failures under one name in any case are counted as one.

### Calls on a name

A call reading or changing what a user holds (`Passkeys#of`, `#find`,
`#clear`, `#remove`, `Totps#of`, `#remove`, `Users#password?`,
`#addresses_of`, their keys) acts on the user the name finds whatever
its case (`clear("Bob")` clears bob's passkeys), and raises
`Users::Error` (`user_unknown`) for a name no user has, rather than
answering as for one holding nothing.

The reads a sign-in or a session's check makes (`identity`,
`password_identity`, `gens`) answer nil for one, a user who may be
gone.

### A malformed name

A name `Users::NAME` refuses (holding anything but ASCII, or a space)
is malformed and finds no user, even one whose case folds to an ASCII
letter (U+212A KELVIN SIGN is no `k`), or that a store comparing with
padding would take for one (`alice `): it is counted with every such
name, and no sign-in by it clears that count. Where `sign_in_named` is
true such a text may be an address ([Signing in by an
address](hooks.md#signing-in-by-an-address)): each is counted apart, and
a sign-in by it clears its own count.

What `Users` refuses is a `Users::Error`, whose `said` is the Message
([What sesam says](refusals.md#what-sesam-says)).

## Taking an account back

A password set (`Users#password!`) or every passkey removed
(`Passkeys#clear`) is a change of a way in: it leaves open the sessions
the user holds, whoever signed in to them. Nor does it touch the other
ways in, and whoever held the account may have left one of their own: a
passkey, or an API key where `own_keys` is true. An administrator taking
an account back from someone ends all of it, and what was given on the
user's behalf:

```ruby
users.password!("alice", "another long password")
Sesam::Passkeys.new(store).clear("alice")
users.keys_of("alice").each { users.unkey("alice", it.id) }
users.end_sessions!("alice")
users.end_given!("alice")
users.uninvite("alice")
```

Her programs then want new keys, and she registers her passkeys again.
To keep those known to be hers, look at each first (`Passkeys#of`,
`Users#keys_of`: a label, and when it was made) and remove the others
alone. An authenticator app she did not set up goes with
`Sesam::Totps.new(store).remove("alice")`.

Where users ask for links (`recovery`), put right first the address the
application mails them to: whoever held the account may have changed it,
and would have the next link. sesam keeps none, so nothing here does it.

Or send an invitation whose policy ends them as it is spent
(`invitation: { sessions: :end, passkeys: :drop, keys: :drop, ... }`):
until then they stay open.

## Locking a user

`users.lock!("alice")` keeps her out by every way in until
`users.unlock!("alice")`, what is hers left as it is:

| | Locked | Unlocked |
| --- | --- | --- |
| password, passkey, second proof | refused | as before |
| API keys | refused (401) | as before |
| sessions | ended | she signs in again |
| invitation, recovery link, one-shot link, token | withdrawn, none made | issued again |
| `sesam.sign_in`, `link`, `token` for her | `Users::Error`, `user_locked` | as before |
| a session she acts as another by (`how: "as"`, `by: "alice"`) | ended | she asks for it again |
| a LAN address she is known at | the device's (`lan:ADDR`), no one's | hers |

- She is refused as for a wrong password, by the same answer: a lock
  said would tell a guesser that the password was right. An
  administrator tells her.
- What was given out does not come back: a link in a mailbox no longer
  hers opens nothing once she is unlocked.
- An application calling the core itself goes by the identities it
  answers (`password_identity`, `key_identity`, `Passkey#authenticate!`),
  nil for one locked. `key_owner` says whose a key is, not whether it
  opens.
- An administrator may change what she holds meanwhile (her password, a
  passkey withdrawn); an invitation is refused (`user_locked`).
- The LAN admits a device, whoever is locked: a route only some may use
  asks `sesam.user!`.
- `Users#list` says since when (`locked`), nil for not. Both answer
  whether they changed anything. The reason, or an end, is the
  application's to keep.

[The command](command.md) has `lock` and `unlock`.

## Importing users

An application that already has users moves them to sesam with what they
hold, so that nobody chooses a new password nor changes a key in a
script. `require "sesam/import"` gives the calls, loaded only where asked
for:

```ruby
require "sesam/import"

import = Sesam::Import.new(store)
store.transaction do
    users.add("alice")
    import.password("alice", "scrypt$16384$8$1$SALT$HASH")   # => true
    import.key("alice", "SHA-256 of the key", label: "script")  # => true
end
```

- **A password** is given as its hash, never in clear: scrypt alone, as
  `Password.digest` writes it. `SALT` and `HASH` (32 bytes) are in padded
  base64 (`[bytes].pack("m0")`), the cost before them as `N$r$p`: N a
  power of two from 1024 to 1048576, r and p from 1 to 16. Any other is a
  `Sesam::Import::Error`, bcrypt and argon2 among them: those users
  are sent an invitation instead. One cheaper than sesam's own cost is
  made again at it by the first sign-in.
- **A key** is given as its SHA-256 digest in hexadecimal
  (`OpenSSL::Digest.hexdigest("SHA256", key)`), and is then sent as any
  other (`Authorization: Bearer KEY`, `api_keys` true). Only a key drawn at
  random, 128 bits or more, and holding no space, is worth importing: a
  chosen word is soon found from such a digest. `now:` is the moment it was
  made. One another user holds is an `Import::Error`.
- **Run again**, an import leaves what is there and answers `false`: a
  password its user changed since is not put back. A key they removed
  since is: import once, before the application serves with sesam.
- The user is added first (`user_unknown` else), and in a transaction, as
  above, an error keeps nothing of it.

Passkeys are not imported: each is bound to the handle it was registered
under, which sesam makes its own way.

## Restoring a backup

A store restored from a backup is as it was that day, and what was
ended since is open again: sessions ended, a key or a passkey
removed, an invitation or a one-shot link spent, a password replaced, a
user removed; and a user locked since is let in again. sesam cannot
tell. Before the application serves again,
on either store, end every session and withdraw every invitation:

```ruby
users.names.each do |name|
    users.end_sessions!(name)      # their sessions and tokens
    users.end_given!(name)         # what was given on their behalf
    users.uninvite(name)           # their invitations, recovery links too
end
```

then look at what opens an account for good, the keys and the passkeys
each user holds, and remove those that had been:

```ruby
passkeys = Sesam::Passkeys.new(store)
users.names.each do |name|
    users.keys_of(name).each { puts "#{name}: key #{it.id}, #{it.label}" }
    passkeys.of(name).each { puts "#{name}: passkey #{it.id}, #{it.label}" }
end
# users.unkey(name, id), passkeys.remove(name, id)
```

Everyone signs in again, with the password they had that day: one
changed because someone else knew it is changed again.

## Invitations

An invitation lasts a week unless told, and the newest withdraws
those still open: one per user, a key of the store, so of two issued
at once the one that meets the other is issued again, once, over it
(not inside a transaction of the caller's: a `Sesam::Conflict`
there).

One created more than five minutes ahead of the server's clock
(`Sesam::Spent::SKEW`) is not open, as a session or a token so issued
is none: a clock that ran ahead and was set right would otherwise
leave its links open for as long as it was off. The next one issued
withdraws it.

### Issuing one

`invite` gives its block the token in the transaction that issues it,
and answers nil where the block rolls it back (`store.rollback!`: a
mail that could not be sent); a `Sesam::Conflict` the block raises is
the caller's, raised at once, never met by issuing again.

A recovery link (`recovery: true`) is not issued over an open
invitation, an administrator's or another recovery link: nil, the
block not run, checked in the transaction that would withdraw it, so
that of two asks at once the second issues nothing rather than
withdraw the link the first mailed.

### Spending one

`accept_invitation` runs its block in the same transaction: what the
block refuses leaves the invitation open. An invitation spent or
withdrawn is deleted, its row with it: two spending one at once, the
one that deletes no row spends nothing.

### The time a check takes

A wrong password and an unknown name take the same time, the name
checked against a decoy hash at `Password::COST`; a hash kept at
another cost checks in another time: a weaker one until its user's
next right sign-in rewrites it, a stronger one for good.

