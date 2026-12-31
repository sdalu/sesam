# Replies and hooks

Back to the [README](../README.md).

## At a glance

Each hook of `Sesam::Web::Hooks`: what it is called with, whether it
runs inline, in the request, or on the outbox, off the request's
thread, and what it answers where the application leaves it out.

| Hook | Runs | Default |
| --- | --- | --- |
| `changed(ctx, change, store)` | inline | `nil` |
| `notify(ctx, name, kind, **data)` | outbox | `nil` |
| `second_by(ctx, name, first, usable)` | inline | per proof, below |
| `named(ctx, text)` | inline, outbox | `nil` |
| `confirm_by(ctx, name, usable, kind)` | inline | per proof, below |
| `send_code(ctx, name, code, why)` | inline | `nil` |
| `check_password(ctx, name, password)` | inline | `:unavailable` |
| `profile(ctx, name)` | inline | `{}` |
| `reachable?(ctx, name)` | outbox | `false` |
| `send_invitation(ctx, name, token)` | outbox | `nil` |
| `recovery_asked(ctx, name, store)` | outbox | `nil` |

The two renderers of `Sesam::Web::Replies`, and what each makes where
the application leaves it out.

| Renderer | Default |
| --- | --- |
| `answer(ctx, data)` | `application/json`, `{ data }` |
| `refusal(ctx, failed)` | `application/json`, `{ error, field, code, values }` |

## In full

## Replies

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
(`Sesam::Error`). A renderer writes nothing of the answer it renders:
a write through its Context's `api` (a `sign_in`, a cookie) raises
`Sesam::Web::AnswerError` naming it, as does a refusal the
`refusal` renderer raises (docs/fronts.md, "Refusals and
exceptions"):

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

### What every answer carries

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

### The request's body

The body is sesam's to read (`sesam.body`): the JSON object, parsed
once and kept with the request (under `sesam.body` in its env, sesam's own
to read: call `sesam.body` instead), so that every later
call, the application's then sesam's, returns the same object; 415
for a body said to be anything but `application/json`, an empty one
too, and for one said to be nothing unless it is empty; 422 for one
that is no object. It is read at most 64 KiB (`Web::Body::MAX`): 413
`body_too_large` past it, a `Content-Length` saying more refused
before any read, and the read stopping there whatever it says. Every
string in it, key or value at any depth, is valid UTF-8 free of NUL,
else 422 `body_not_text`: what a route hands a regex or the store is
text.

## Hooks

The hooks are an object of the application's, given its front as
`hooks:`: an instance of a subclass of `Sesam::Web::Hooks`, built
with the application's own data (`MailHooks.new(emails:)`), shared by
every request and frozen by the Endpoint, so that it holds no
request's state. Each hook is a public method of it, given the
request's Context first (`ctx`: `ctx.request`, its Rack request;
`ctx.settings`, the Endpoint's Settings; `ctx.api`, the request's
Api); a helper of its own is private. A hook runs as the hooks
object, never as the application: no `settings`, helper nor `status`
of the application's there. It returns its value: one left by a throw
(a framework's halt or redirect) raises `Sesam::Error` naming it, and
the transaction it ran in (`changed`'s, `recovery_asked`'s) keeps
nothing; it refuses with `ctx.api.refuse`. What it writes to a
database other than the store's is not taken back with that
transaction. What the subclass leaves out answers as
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


### The hooks one by one

- `changed(ctx, change, store)`: in the store's transaction where a
  user's way in changed or their sessions ended (or the block of
  `sesam.confirm!` ran, or that of `sesam.spend!` given `kind:`),
  handed the change (`Sesam::Web::Change`); on a SequelStore,
  `store.db` writes in it; by default nothing. The change holds what
  an audit row records:
  - its `name`;
  - its `kind` (`:password_set`, `:passkey_added`, `:passkey_removed`,
    `:totp_added`, `:totp_removed`, `:key_added`, `:key_removed`,
    `:sessions_ended`, `:session_ended`; for the application's own, the `kind:` `sesam.confirm!` or `sesam.spend!`
    was given, nil for none);
  - the `proofs` that confirmed it (`kind`, `at`):
    - for a passkey or an app added, the confirmation given at the
      first call, which its ceremony or pending token carries;
    - for an invitation, the second proof it took, none where it
      asked none;
  - their `how`;
  - the `client` (the caller, nil on a route open to all: an
    invitation).

  A `store.rollback!` there refuses the change (409
  `change_refused`): nothing kept, no session given, no `notify`, and
  an invitation it was spent on still open.
- `notify(ctx, name, kind, **data)`: after it, or after a one-shot
  link spent (`:link_spent`), one of sesam's own kinds (the list is
  `Sesam::Web::Change::KINDS`, as `sesam.confirm!` in
  [fronts.md](fronts.md#the-fronts) gives it), and the application's
  own kind given to `sesam.confirm!`'s block or `sesam.spend!` as
  `kind:` (none where it gives none); by default nothing.
  - `data` is what that block told by `sesam.tell(**data)`:
    - called in the block of `sesam.confirm!` or `sesam.spend!`,
      either given `kind:`, it adds to what the change's notice
      carries, as the change left it (several calls merge, a later
      key winning);
    - Symbol keys and plain values only (String, Integer, Symbol,
      nil, true, false; `TypeError` else), kept as a frozen copy;
    - called anywhere else it raises `Sesam::Error`;
    - sesam's own kinds tell no data; one of the application's own
      takes `**data` (the Endpoint refuses a notify taking no `**`),
      so that what a route tells never fails it on a worker.
  - It is told once the change is kept, off the request's thread, by
    the outbox (`settings.outbox`, a `Sesam::Outbox`):
    - Recovery asks wait in a queue of their own, the sessions said seen
      (`own_sessions`) in another, the notices and the rest in a third,
      each with two workers and at most 100 events,
      those being run among them (two run, 98 wait), one more dropped
      and said by its kind
      (`sesam: outbox full, recover dropped`): a burst of recovery
      asks drops recovery asks, never a notice, which only a flood of
      kept changes could drop.
    - An event running past `outbox_timeout` seconds (30 unless
      given) is ended, said as a failure of `Timeout::Error`, its
      worker free for the next. It is interrupted wherever it is
      (Ruby's `Timeout`), so a hook may be cut mid-way, a mail
      half-sent included: a hook that must not be bounds its own work
      under the timeout (its mailer's own timeouts).
    - A failure there is said on the server's output by its class and
      an id (`sesam: notify failed: IOError (id 9f2c41d07a6b3e85)`),
      and the change, kept, is answered as made. So is an event the
      system gives no thread for (`ThreadError`, the process at its
      limit), which is not run.
    - `outbox.drain` waits for what was delivered (`drain(within: 5)`
      no longer than that): a test reads what it was told after it.
    - At exit the process waits for what is queued, 5 seconds at
      most: what is still waiting then is lost, said by nothing. A
      recovery link being mailed as the process exits is withdrawn.
    - That wait is an `at_exit`'s, which a process replaced by `exec`
      never runs: Puma's hot restart (`SIGUSR2`, `pumactl restart`)
      drops what waits. Close the outbox in the server's hook before
      it, in `config/puma.rb` with the application's settings at hand:

      ```ruby
      before_restart { settings.outbox.close(within: 5) }
      ```

    - `outbox.close(within: 5)` ends an outbox for good: what was
      delivered is done, for five seconds at most unless told; past them
      what waits is dropped, said by its number, and what runs is ended
      with its `ensure`s, a recovery link being mailed withdrawn. These
      are given as long again, all together, so that `close` returns
      within twice its bound. A mailer whose own `ensure` waits for a
      server that no longer answers (Net::SMTP's says QUIT and reads the
      reply) may take longer: an `exec` then cuts it, and the link stays
      open until it lapses. Bound the mailer's reads under `within`
      (`read_timeout`). An event delivered after is dropped and said
      (`sesam: outbox closed, notify dropped`). Closing again does
      nothing. An application that makes its settings anew in a running
      process closes the outbox of the ones it leaves, whose workers
      wait for ever otherwise.
    - A process killed outright (`SIGKILL`, a crash) withdraws nothing:
      a recovery link it had made stays open until it lapses
      (`recovery[:lasts]`), mailed or not, and its user is mailed no
      other meanwhile.
- `second_by(ctx, name, first, usable)`: what a sign-in by `first`
  (`password`, `passkey`) asks besides, among `usable` (the kinds in
  `second` the user can give, `first` left out); it returns an Array,
  `[]` for none,
  which signs in at once (anything else raises `Sesam::Error`, as
  does a kind `second` does not name, beside others or not; one the
  user cannot give is dropped). By
  default, after a password, `usable` but a mailed code; after a
  passkey, nothing. Answer kinds of `usable` alone: where every kind
  asked is outside it, the user is refused (403 `second_unavailable`)
  at each sign-in. `["totp"]` for everyone shuts out every new user,
  and an invitation, which enrols no app, does not bring them back
  ([An app wanted of everyone](#an-app-wanted-of-everyone)).
- `confirm_by(ctx, name, usable, kind)`: what confirms a change
  where `sesam.confirm!` is not told, among `usable`; `kind` the
  change's (`:password_set`, `:passkey_added`, `:passkey_removed`,
  `:totp_added`, `:totp_removed`, `:key_added`, `:key_removed`,
  `:sessions_ended`, `:session_ended`; for the application's own, the `kind:` `sesam.confirm!` was given, `nil`
  for none). It is not called for a caller who can give nothing (the
  LAN, a marked session). A kind no list names, and no `fresh`, raises
  `Sesam::Error`, beside others or not; one the user cannot give is
  dropped. By default:
  - for `:totp_removed`, `totp` alone where it is usable (the
    password, which a guesser may hold, does not take the second
    proof off; a lost device is an administrator's invitation);
  - otherwise all but a mailed code, and but `totp` where `password`
    is among them;
  - `code` where it is all they can give (a code not sent, 422
    `code_not_sent`, never falls back to `fresh`);
  - and `fresh` only where nothing else.
- `send_code(ctx, name, code, why)`: hands a code over (mailed, to
  the address the application keeps), `why` `:second` or `:confirm`;
  `true` once it is, and anything else is a code not sent (422
  `code_not_sent`). By default nil: no code is sent.
- `check_password(ctx, name, password)`: `:right`, `:wrong` or
  `:unavailable`, where the passwords are a directory's
  ([Passwords kept elsewhere](#passwords-kept-elsewhere)); by default
  `:unavailable`.
- `profile(ctx, name)`: merged into `GET /session` and the invitation
  check; by default `{}`. `name` is always a user's: it is not called
  for a LAN address no user has. A key of sesam's own there raises
  `Sesam::Error` rather than replace it, on both routes alike:
  `name`, `via`, `how`, `by`, `password`, `confirm`, `origin`,
  `sign_in`, `expires_at`, `second` (`Web::SessionRoutes::OWN`).
- `named(ctx, text)`: the user `text` names besides a login (an email
  address), for a link asked for, and for a password sign-in where
  `sign_in_named` is true
  ([Signing in by an address](#signing-in-by-an-address)); by default
  `nil`.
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
  by the outbox (`outbox_timeout`), withdraws the invitation: a mail
  cut may have gone out, its link then no longer works and its user
  asks again, rather than wait out the open one.

### Signing in by an address

With `sign_in_named: true`, `POST /session/password` takes as `name` a
login, or what `named` knows a user by: the user typing
`alice@example.org` signs in as `alice`, by her password. A login wins
over what the hook answers. What `named` is for a link asked for, it is
no more: it now decides whose password is checked, inline, in every
sign-in, a login's too. So it:

- answers one user's name for an address that user proved theirs, by an
  exact match (its case apart), and nil for any other: an address two
  users share is nobody's;
- takes the same time whether or not it finds one (a query on an
  indexed column does; a call to a directory may not), or its time says
  who has an account;
- never logs `text`: a password typed in the wrong field is there;
- raises for no address it does not know: an exception is a 500, for
  someone signing in by their login too;
- refuses nothing (`ctx.api.refuse`): sesam answers an address of
  nobody's as a wrong password.

It is given `text` frozen, without the spaces around it, never empty nor
past 254 characters, and what it answers is read as a user's name: one no
user has is nobody.

A try is counted by the text typed, not by the user it names, or a login
locked would say whose an address is ([The limits](routes.md#the-limits)).

### Passwords kept elsewhere

With `passwords: :asked`, sesam keeps no password: the hook
`check_password` asks who does, an LDAP directory say, at each password
sign-in and wherever one confirms a change (`current`). The rest is
sesam's as before: the failures counted, the second proof, the lock, the
sessions.

```ruby
require "net/ldap"  # the application's own gem (net-ldap)
require "net/ldap/dn"
require "timeout"

class DirectoryHooks < Sesam::Web::Hooks
    TLS = { method: :simple_tls,
            tls_options: { verify_mode: OpenSSL::SSL::VERIFY_PEER } }.freeze
    # No such entry, wrong name or password.
    WRONG = [32, 49].freeze
    DOWN = [Net::LDAP::Error, SystemCallError, SocketError, IOError,
            OpenSSL::SSL::SSLError, Timeout::Error].freeze

    def initialize(host:, people:)
        super()
        @host = host
        @people = people  # "ou=people,dc=example,dc=org"
    end

    def check_password(_ctx, name, password)
        ldap = directory("uid=#{Net::LDAP::DN.escape(name)},#{@people}",
                         password)
        return :right if Timeout.timeout(5) { ldap.bind }
        code = ldap.get_operation_result.code
        WRONG.include?(code) ? :wrong : :unavailable
    rescue *DOWN
        :unavailable
    end

    private

    def directory(username, password)
        Net::LDAP.new(host: @host, port: 636, encryption: TLS,
                      auth: { method: :simple, username:, password: })
    end
end
```

Its settings, a passkey being offered beside the directory's password:

```ruby
settings = Sesam::Settings.new(
    store:, session:, proxies:, fresh_for: 600, passkey:,
    sign_in: %w[password passkey], passwords: :asked,
    invitation: { sessions: :end, passkeys: :drop }
)
```

What the hook answers:

- `:right` signs in, or confirms; `:wrong` is a failure, counted;
- `:unavailable` (the directory is down, or slow) is 503
  `password_unavailable` and counts none, so that an outage locks no one
  out. A try is counted until the hook answers, though: five of one user
  waiting on a slow directory have a sixth refused (429). Anything else, `true` among them, raises `Sesam::Error`.

What it is given, and must hold to:

- `name` is the user's as sesam keeps it; at a sign-in it may be a text
  that is no user's, as it was typed, asked all the same so that the time
  taken does not say who has an account. **Escape it** before it goes into
  a DN or a filter. A reserved name is refused unasked, and a malformed
  one, except where `sign_in_named` is true: any text may be an address.
- Both are frozen copies.
- `password` is never empty: a directory may take a bind with no password
  for an anonymous one, and answer that it went well.
- Neither is logged. The connection is encrypted, and the server's
  certificate verified: `net-ldap` verifies none where it is given no
  `tls_options`.
- It runs in the request, holding no store: it bounds its own time.
- Its codes are the directory's: see what yours answers for an account
  locked or expired, `:wrong` rather than `:unavailable`, which would say
  that it is there.

**A directory that locks an account after some failures lets a stranger
lock its user out**, everywhere that directory is used. sesam counts by
name and address together, never by a name alone
([The limits](routes.md#the-limits)): from several addresses, tries reach
the directory without end. Have it lock for a few minutes only, or slow
down instead.

Users are still sesam's: their sessions, passkeys and keys hang on a row
of its store. A name the directory knows and sesam does not is refused,
unless the hook adds it once the directory said `:right`:

```ruby
ctx.settings.with_users { it.add(name) unless it.exists?(name) }
```

An address is no name (`add` raises): where `sign_in_named` is true, add
the login the directory gives for it, which `named` then answers.

What else changes:

- No route sets a password: `PUT /session/password` and
  `POST /session/invite` are 404 `password_elsewhere`. One left in the
  store from before is not read. It opens again if `passwords` goes back
  to `:kept`: `Users#unpassword!` drops it.
- An invitation, or a recovery link, sets a passkey alone, and the check
  of one names only that in `sign_in`. Where `sign_in` names passwords
  alone there is nothing to set: `invitation` and `recovery` are refused.
- `GET /session` says `password: true` of every user.
- `password_on_passkey` is not said, there being none to drop.
- **Someone taken out of the directory keeps their open sessions**, their
  passkeys and their keys: sesam is told nothing. A job of the
  application's locks who is gone (`Users#lock!`), or `lifetime` is short.
- A `Sesam::CLI` leaves out what sets a password: `without "password"`;
  and where `sign_in` names passwords alone, `add` and `invite` too, whose
  link would open nothing.

### After the answer: the outbox

These four, `named` for a link alone, run on the outbox's workers,
asynchronously: the route
queues the event while it is still answering, so a hook may start,
or finish, before the answer is rendered or sent, and the answer
neither waits for it nor says it ran. Only `recovery_asked` runs in
a transaction (the invitation's), and `send_invitation` once that is
kept. A thread-local the application set for the request (who acts,
for an audit) is not there, so they take what they need from the
request itself: where it came from and how, never its body nor a
credential it bore.

### The Context an outbox hook is given

Each is given the Context of a request of its own, not the route's:

- no caller admitted, no `params`, `rack.input` empty;
- a `ctx.api` (`Web::OutboxApi`) that keeps `settings` and `open?`
  and raises `Sesam::Error` for every operation reading the caller or
  writing an answer (`admit!`, `who`, `sign_in`, `token`, `body`,
  `answer`...), which would act on a copy of the env;
- a Rack request whose env holds only these keys of the request's
  (`Web::Detached::KEPT`):
  - `REQUEST_METHOD`
  - `SCRIPT_NAME`
  - `PATH_INFO`
  - `QUERY_STRING`
  - `SERVER_NAME`
  - `SERVER_PORT`
  - `HTTP_HOST`
  - `rack.url_scheme`
  - `HTTPS`
  - `REMOTE_ADDR`
  - `HTTP_FORWARDED`
  - `HTTP_X_FORWARDED_FOR`
  - `HTTP_X_FORWARDED_HOST`
  - `HTTP_X_FORWARDED_PROTO`
  - `HTTP_X_FORWARDED_SSL`
  - `HTTP_X_FORWARDED_SCHEME`
  - `HTTP_X_FORWARDED_PORT` (so that `ctx.request.url` builds the
    request's own link behind a proxy)
  - `HTTP_ACCEPT_LANGUAGE`
  - `HTTP_USER_AGENT`
  - `rack.errors`
  - `rack.logger`

### An app wanted of everyone

`second_by` cannot ask an app its user has not set up yet. Let them
sign in without, and hold the application's own routes until one is
there, as `GET /totp` says it and `Totps#of` reads it. On Sinatra,
`/enrol` being the application's page calling `POST /totp/secret` and
`POST /totp`:

```ruby
before do
    next if request.path_info == "/enrol"

    user = sesam.user!
    kept = sesam.settings.store { Sesam::Totps.new(it).of(user) }
    redirect "/enrol" unless kept
end
```

sesam's own routes answer before the application's filters, so the
session is given and the app can be set up meanwhile.

### What an outbox hook may trust

That URL is only as trusted as the request's `Host`, which the asker
writes: a link mailed to a user is built from the application's
configured base URL, never from the request (examples/recovery's
`APP_URL`).

No `Authorization` header, no cookie, no session: no password, key or
cookie outlives the answer in a queued event. What a hook needs of the
body is handed to it (recovery's `who`). `notify` is given such a
Context too.

### When an outbox hook fails

A failure of `send_invitation` is said on the server's output by the
exception's class and a random id
(`sesam: no link for alice: IOError (id 9f2c41d07a6b3e85)`), never by
its message, which may hold an address or the link itself: the
application logs more in its own hooks. A test waits for them with
`settings.outbox.drain`.

### Checking the hooks at boot

The Endpoint checks the hooks against the settings, at boot, raising
`Sesam::Web::BindError` naming what it found; no hook is called
there. A hook is the application's own wherever its object finds it
below `Sesam::Web::Hooks` (its class, a module it includes, a class
between them, the object's singleton), as told by the method's owner:
sesam's defaults alone are not.

### What the hooks object may answer

Each hook is public, and each of the application's own takes what
sesam calls it with, the Context then the positional arguments listed
above, and no required keyword (compared by the method's parameters,
the hook never called); its `notify` takes `**`. What else the object
answers is refused:

- Any other public method of the hooks object's is refused: a hook
  misspelt (`send_invite`) would leave the default answering.
- So is a hooks object, or a Replies, answering any public method of
  `Object`'s below `Object` (`freeze`, `dup`, `clone`, `==`,
  `respond_to?`, `method`..., and one a gem gives every object, as
  `to_json`): the checks call them and trust what they say, and the
  Endpoint keeps the very object it was given, frozen.

### The hooks the settings need

Where the settings need one, the application defines it:

- `recovery` needs `reachable?` and `send_invitation` (`named` and
  `recovery_asked` stay optional);
- `sign_in_named` needs `named`;
- `passwords: :asked` needs `check_password`;
- `code` in any list needs `send_code`;
- `code` in `second` needs `second_by` too, whose default never asks
  a code, as does any `second` where `sign_in` names no password: the
  default asks nothing after a passkey, so that `second` would be
  asked of nobody;
- `confirm_by` is never needed: a page asks a code by
  `sesam.confirm!(body, by: %w[code])`.

A hook its settings would never call is refused as well:

- the four recovery hooks without `recovery`, but `named` where
  `sign_in_named` is true;
- `check_password` where `passwords` is `:kept`;
- `send_code` with no `code` in any list;
- and `second_by` with `second` empty.

