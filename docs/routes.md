# The routes

Back to the [README](../README.md).

## At a glance

Each route of sesam's route table, whether it is open to all (a
caller not signed in reaches it) and what it does:

| Verb | Path | Open | What it does |
| --- | --- | --- | --- |
| `GET` | `/session` | no | who is calling, and what confirming takes |
| `POST` | `/session/password` | yes | sign in by name and password |
| `PUT` | `/session/password` | no | change one's password |
| `DELETE` | `/session` | yes | sign out this browser |
| `DELETE` | `/sessions` | no | sign out everywhere |
| `POST` | `/session/challenge` | yes | passkey sign-in: the options |
| `POST` | `/session` | yes | passkey sign-in: the answer |
| `GET` | `/passkeys` | no | list one's passkeys |
| `POST` | `/passkeys/challenge` | no | add a passkey: the options |
| `POST` | `/passkeys` | no | add a passkey: the answer |
| `DELETE` | `/passkeys/:id` | no | remove a passkey |
| `POST` | `/session/confirm/challenge` | no | confirm by passkey: the options |
| `POST` | `/session/second/challenge` | yes | second proof by passkey: the options |
| `POST` | `/session/second` | yes | give the second proof of a sign-in |
| `GET` | `/totp` | no | whether one's app is set up |
| `POST` | `/totp/secret` | no | a new app secret, shown once |
| `POST` | `/totp` | no | keep the app, once its first code is right |
| `DELETE` | `/totp` | no | remove the app |
| `GET` | `/keys` | no | list one's API keys (with `own_keys`) |
| `POST` | `/keys` | no | a new API key, shown once (with `own_keys`) |
| `DELETE` | `/keys/:id` | no | remove an API key (with `own_keys`) |
| `GET` | `/sessions` | no | list one's sessions (with `own_sessions`) |
| `DELETE` | `/sessions/:id` | no | end one of them (with `own_sessions`) |
| `POST` | `/session/second/code` | yes | send a code for a second proof |
| `POST` | `/session/confirm/code` | no | send a code to confirm a change |
| `POST` | `/session/invite/check` | yes | whose invitation, not spent |
| `POST` | `/session/invite` | yes | spend an invitation on a password |
| `POST` | `/session/invite/challenge` | yes | spend one on a passkey: the options |
| `POST` | `/session/invite/passkey` | yes | spend one on a passkey: the answer |
| `POST` | `/session/invite/key/challenge` | yes | the key an invitation asks: the options |
| `POST` | `/session/recover` | yes | ask for a recovery link |
| `POST` | `/session/link` | yes | spend a one-shot link |

## Listing them

`require "sesam/web/routes"` gives the same list to an application's
code, for its API's description, a proxy's rules, or a test that no path
of its own is one of sesam's:

```ruby
require "sesam/web/routes"

routes = Sesam::Web::Routes.of(settings)
routes.first               # verb "GET", path "/session", open false, on true
routes.select(&:on?).map { "#{it.verb} #{it.path}" }
```

Every route is in it, whatever the settings, but the `/keys` ones where
`own_keys` is false, and `GET /sessions` and `DELETE /sessions/:id` where
`own_sessions` is: those paths are then the application's. `on?` says
whether the settings turn on what the route is for (a passkey's, where
`passkey` is given). One that is off refuses, and is sesam's all the
same: an application's own route on that verb and path is never reached.
`open?` is the table's *Open*.

## Route by route

- `GET /session`: who is calling: name, via, how and by (as
  `sesam.caller` says), the profile (a user's, none for a LAN address
  no user has), password set, what confirming
  them takes (`confirm`), the passkeys' origin, the ways in
- `POST /session/password` (open): signs in by name and password, or
  answers 202 where a second proof follows; with `sign_in_named`, `name`
  is a login or an address ([Signing in by an
  address](hooks.md#signing-in-by-an-address)), and the answer's `name`
  the login
- `POST /session/second/challenge`, `POST /session/second` (open): the
  second proof, with the first's `pending` token
- `PUT /session/password` (404 `password_elsewhere` where `passwords` is
  `:asked`, as is `POST /session/invite`): changes one's password,
  confirmed as
  `sesam.confirm!` says (the `current` password, a passkey's
  `credential`, an app's `totp`, ...); other sessions end,
  and a browser's is given again, as it came.
  This, `DELETE /sessions`, the `/passkeys`, `/totp` and `/keys`
  writes refuse a marked session (403, `proof_required`), which may
  list the passkeys and the API keys, and a key (403, `session_required`): a way in is
  changed by a session, so that a key left in a script never moves
  the account's way back in. A LAN caller with no session is 403
  `user_required` there
- `DELETE /session` (open): signs out this browser only: a copy of
  its cookie stays valid until it lapses or the user's sessions are
  ended (`DELETE /sessions`, or `Users#end_sessions!`); with
  `own_sessions` true, the copy ends too
- `DELETE /sessions`: signs the user out everywhere, this browser
  included: every session of theirs ends (`Users#end_sessions!`) and
  this browser's cookie is dropped; 200 `{ name }` ([Signing out
  everywhere](#signing-out-everywhere))
- `POST /session/challenge`, `POST /session` (open): signs in by
  passkey, two calls; the authenticator must verify its user (asked
  `required`), or the answer is 403 `passkey_refused`. An answer
  altered in any field is that refusal too, never an error, whatever
  the webauthn gem raises on it (counted, its ceremony spent), as it
  is 422 `passkey_not_registered` wherever a passkey is registered;
  what sesam's own code raises meanwhile (the store's failure, a bug)
  is raised as it was
- `GET /passkeys`, `POST /passkeys/challenge`, `POST /passkeys`,
  `DELETE /passkeys/:id`: one's passkeys ([Managing
  passkeys](#managing-passkeys))
- `POST /session/confirm/challenge`: the options of a passkey that
  confirms a change (its assertion goes in `credential`, as
  `sesam.confirm!` says), offering the caller's passkeys able to
  confirm and never a security key; 403 `user_required` to a LAN
  caller with no session, 404 `passkey_off` where no `passkey` is
  given, 403 `passkey_none` to a user with none able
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
- `GET /keys`, `POST /keys`, `DELETE /keys/:id`: one's own API keys,
  where `own_keys` is true ([Managing API keys](#managing-api-keys))
- `GET /sessions`, `DELETE /sessions/:id`: one's own sessions, where
  `own_sessions` is true ([Managing sessions](#managing-sessions))
- `POST /session/invite/check` (open): whose invitation a token is,
  without spending it, and `second`, what its spend asks besides
  (`["passkey", "totp"]`, `["passkey"]`, `["totp"]`, or `[]`)
- `POST /session/invite` (open): spends it on a password, with an
  app's code (`totp`) and a passkey's assertion (`key`) where
  `second` says so; the user's other sessions end where the issuer's
  `sessions` says `:end`. The token is found open
  first, a lookup counted as the check's, then the password checked,
  then a proof the spend asks and the body lacks refused (403
  `confirmation_required`), and the password hashed only then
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

### Signing out everywhere

`DELETE /sessions` is:

- A change, confirmed by its body as `sesam.confirm!` says (kind
  `:sessions_ended`, the same 403 codes as the other changes when
  the proof is missing or wrong), refused to a key (403,
  `session_required`), 401 without a session.
- As every change does, it also withdraws the user's recovery
  links and renews their ways generation, so a link mailed before,
  a second step, a ceremony or a mailed code pending closes.
- A browser on a trusted network keeps being admitted by its
  address once its cookie is dropped.
- The user's API keys stay: `DELETE /keys/:id` or `Users#unkey` ends
  each.
- A session given by a one-shot link cannot do it (a marked
  session).
- Its confirmation is counted by the session, as every
  confirmation is: one who holds a copy of the cookie can make it
  answer 429 for a while, which the owner passes by signing in
  again and calling from the new session.

### Managing passkeys

`GET /passkeys`, `POST /passkeys/challenge`, `POST /passkeys` and
`DELETE /passkeys/:id`:

- Adding one is confirmed at the challenge, removing one on the
  DELETE, each by its body as `sesam.confirm!` says (the `current`
  password, a passkey's `credential`, ...).
- The answer to `POST /passkeys` counts only for a challenge this
  caller asked to register.
- A passkey not there is 404 `passkey_unknown` before the DELETE's
  confirmation, which then spends no proof.
- `discoverable: false` in the challenge's body registers a
  security key (not stored by the authenticator, offered by its
  id: a second factor, not a way in alone; 404 `security_key_off`
  where `second` names no passkey, before the confirmation is
  checked, since it would serve for nothing).
- `GET /passkeys` answers `[{ id, label, discoverable, created_at,
  used_at }]`, the oldest first. `used_at` is when it was last
  accepted, for a sign-in, a second step or a confirmation; null where
  it was not since it was registered, or since sesam records it. It
  says when, not where: a synced passkey is on several devices.

### Managing API keys

`GET /keys`, `POST /keys` and `DELETE /keys/:id`, where `own_keys` is
true. Where it is not, whatever `api_keys` says, they are no routes of
sesam's: the paths are the application's own.

- `GET /keys` answers `[{ id, label, created_at }]`, the oldest first:
  never a secret, of which sesam keeps a digest alone.
- `POST /keys` `{ label }` answers 201 `{ id, label, created_at, secret }`.
  The secret is in this answer and no other: a page shows it once, to be
  copied. The label is cut and trimmed as a passkey's
  ([Labels](passkeys.md#labels)), null where none is left.
- `DELETE /keys/:id` answers `{ removed }`, the id. One that is not
  there, or is another user's, is 404 `key_unknown` before the
  confirmation, which then spends no proof.
- Both changes are confirmed by their body as `sesam.confirm!` says (the
  `current` password, a passkey's `credential`, ...), kinds `:key_added`
  and `:key_removed`: a key outlives the session that made it, and
  `DELETE /sessions` ends none.
- All three are a session's: a key is 403 `session_required`, for the
  list too, and a LAN caller with no session 403 `user_required`. A
  marked session lists them, and changes none.
- A key asks no second proof when it is used. Where `second` guards the
  accounts, `confirm_by` may ask one of its kinds for `:key_added`
  ([The hooks one by one](hooks.md#the-hooks-one-by-one)).

### Managing sessions

`GET /sessions` and `DELETE /sessions/:id`, where `own_sessions` is true
([Sessions kept in the store](sessions.md#sessions-kept-in-the-store)).
Where it is not, they are no routes of sesam's: the paths are the
application's own. `DELETE /sessions` is sesam's either way.

- `GET /sessions` answers `[{ id, current, how, by, agent, created_at,
  seen_at, expires_at }]`, the oldest first: `current` the one asking,
  `how` and `by` as `GET /session` says them, `agent` the browser's
  `User-Agent` when it signed in (its own word, 255 characters at most:
  escape it on a page), `seen_at` true to a quarter of an hour, now
  for the one asking. The `id`
  opens nothing: the cookie is signed.
- `DELETE /sessions/:id` ends that one and answers `{ ended }`, the id;
  the caller's own too, its cookie then dropped. One that is not there, or
  is another user's, is 404 `session_unknown` before the confirmation,
  which then spends no proof.
- It is confirmed by its body as `sesam.confirm!` says, kind
  `:session_ended`, and as every change does, withdraws the user's recovery
  links and closes what waits for a second call.
- A session given on the user's behalf (`how` `link` or `as`) is in the list
  too, by whom; asking, it reads the list and ends none (403
  `proof_required`). A key does neither (403 `session_required`).
- One ended does not end those its holder has by acting as another from it
  (`how` `as`, an hour at most): `DELETE /sessions` does.

## An invitation's life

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
            └──────────────────┬─────────────┴──► refused: stays open,
                               │                  but the 5th wrong
                               │                  second proof in a
                               │                  window withdraws it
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

## Ceremonies

A ceremony's challenge is a token of its kind (`ceremony.sign_in`,
`ceremony.register`, ...), bound to its user's sessions and ways,
and spent once in the store, so an answer sent again with its cookie
is refused. The anonymous sign-in challenge (`POST /session/challenge`)
names no user, so it binds no generation: only its time and its one
spend limit it.

A ceremony begun ends with its user's sessions or a change of a way
in kept meanwhile (a pending second step, a TOTP enrolment and a
mailed code too), the anonymous sign-in challenge excepted.

Each kind has a cookie of its own, its name the ceremony's followed by
the kind (`__Host-sesam_ceremony_sign_in`,
[The cookies' names](sessions.md#the-cookies-names)), dropped by its
own answer alone: a sign-in page asking its challenge as it loads
closes no registration open in another tab. Two of one kind share the
cookie, and the later is the one open: the earlier tab's answer is
refused, and spends the later's ceremony. `POST /passkeys` answers two
kinds, a passkey's registration and a security key's: with both open,
it takes the one whose challenge the answer signs.

### Registering a passkey

A registration's (`POST /passkeys`) is spent once the request carries
one: one registered spends it in the change that registers it, one
refused by verification spends it too, and its cookie tries no more.
One the application rolls back (its `changed` hook: 409
`change_refused`) leaves it open, the change that spent it undone:
the same answer sent again with its cookie is refused as the
rollback again, not as a ceremony spent. A request refused before the
`credential` is read (passkeys off, no session of their own, a body
with no `credential` object: 404, 401, 403, 422 `credential_missing`)
spends none, and its ceremony stays open.

A credential id is registered once: a registration offering one
registered already, whoever holds it, is refused (422
`passkey_registered`; `Passkeys#add` raises `Passkeys::Taken`), its
record kept, never replaced by another public key and a counter from
zero.

The counter an assertion moves is written only where the record
still holds the public key it was verified against.

### Spending an invitation

The options `POST /session/invite/challenge` answers exclude the
passkeys the user holds (`excludeCredentials`), their security keys
left out, only where the issuer's policy keeps them: dropped by the
spend, the device they were on registers again.

There, none being excluded, registering replaces the old passkey on
the device at once, before the server answers: an authenticator keeps
one passkey for a site and a user. Where the spend is then refused (a
wrong code of the app), the device's old passkey is gone, though the
server still keeps it:

- the invitation stays open, and registering again works;
- given up, or withdrawn at the fifth wrong code, it leaves that
  device no passkey that signs in: a new invitation is needed.

So where the spend asks an app's code (`second` in the invitation's
check), a page asks the code before it calls
`navigator.credentials.create`.

Whatever refuses an invitation's password or passkey leaves the
invitation open, but for the second proofs of its spend (an app's
code `totp`, and a passkey's assertion `key` where a recovery link
asks one): a wrong one is counted by the invitation, and the fifth
within the throttle's window (`second_by_try`) withdraws it, 404
`invitation_closed` after. The count lapses with the window: fewer
wrong ones leave the invitation open, and five more may be tried once
it has passed, as at a sign-in's second step.

## Links asked for

A link asked for (`POST /session/recover`) is answered the same
whether or not it names anyone, and at once, by the same work: the
ask is delivered to the outbox, whose workers look the name up and
hand the link over off the request's thread, which the answer never
waits for, since a mail sent only for someone who exists would
otherwise show in the time it takes.

### When a link is made

It is made only for a user the application can reach (`reachable?`),
so that an open invitation of someone else's is never withdrawn in
vain. It is never made:

- while they hold one an administrator gave them, which the link
  would withdraw;
- while a recovery link mailed them is still open, which their
  mailbox holds (the answer the same, nothing mailed).

It is kept first, then handed over (`send_invitation`, `true` once
handed): a mail failing or cut, or any other result, withdraws it, so
that no link nobody holds stands in the next one's way.

### How often

- An address asks 20 times a window (429 after).
- A name is mailed, for one address asking, 3 times a window
  (`recover_by_try`) and 10 times a day (`recover_by_try_day`), and
  for all of them 30 times a day (`recover_by_name_day`), silently
  after. A link is counted by the three once it is mailed, and by none
  else: asks over an open link, and links withdrawn, count nothing.
- One address asking for someone each time their last link lapses
  spends its own ten, and the owner's asks from another are mailed
  still. A stranger asking from many addresses can spend the thirty
  (an IPv6 subscriber is counted by the /64, and many hold a /56 or a
  /48, hundreds of them or more): the user is then mailed no link
  until the day passes, and an administrator's invitation is the way.
  Raised, `recover_by_name_day` leaves them more asks, and the user
  more mail.

### The example

[examples/recovery](https://github.com/sdalu/sesam/tree/v0.15.0/examples/recovery)
runs it, its hooks printing the mail. A deployment mails it, never
prints it: the server's output is a log, and a link printed there is a
credential in it, a way into the account for whoever reads the log.

## Bodies and limits

Bodies are JSON (`name`, `password`, `current`, `token`, `credential`,
`label`, `discoverable`, `pending`, `totp`, `code`, `sent`, `who`,
`key`).

### What is counted

Counted over the Throttle's window, an IPv6 address by its /64, and by
each process apart unless they share the counts ([Several
processes](limits.md#several-processes)):

- failed sign-ins by name and address (5) and by address (20), the name
  as typed: with `sign_in_named`, a user's login and their address are
  each tried 5 times, 20 in all from one address of the network, and
  one of the two locked leaves the other;
- refused passkey sign-ins by address (20, before the answer is
  checked, so one past the limit spends nothing);
- sign-in challenges issued by address (60);
- failed invitation lookups by address (20).

### The limits

Each limit here is a setting, these numbers unless given. `limits:`
takes a Hash over `Sesam::Settings::LIMITS`' keys, each a whole
number more than 0:

- `sign_in_by_try`
- `sign_in_by_peer`
- `passkey_by_peer`
- `challenges_by_peer`
- `second_by_try`
- `second_by_name`
- `confirm_by_credential`
- `lookups_by_peer`
- `code_guesses`
- `codes_sent`
- `recover_by_peer`
- `recover_by_try`
- `recover_by_try_day`
- `recover_by_name_day`

Another key or value is refused when the Settings is made. Past them,
429, saying in `Retry-After` and in `values.seconds` how long until
one more try is let through: the window at most, shrinking as the
failures lapse.

## What a proof forgets

A proof of who the caller is forgets their name's failures:

- their password matched (at sign-in, where what was typed is
  forgotten too, or as the current one in a change) or a passkey of
  theirs, from that address;
- an invitation spent, from every address, since it is often opened
  on another device (a one-shot link spent forgets nothing). Failures
  by an address typed (`sign_in_named`) lapse with the window: a page
  that signs in after a link does so by the `name` it answered.

An address's own count (20) is never forgotten: a reset does not lift
it.

### Which refusal a request meets

A kind no list names answers 404 on its routes. The passkey routes
answer 404 `passkey_off` where no `passkey` is given (and, on the
sign-in and invitation routes, where `sign_in` names none), each at
a point of its own, after the gate every route passes:

- a cross-site write is 403 `cross_origin`;
- a route not open to all refuses a caller not admitted, 401
  `sign_in_required`.

What a route reads first decides which refusal a request meets:

- nothing, so `passkey_off` stands first: `POST /session/challenge`,
  `GET /passkeys`, `POST /passkeys/challenge` (its confirmation is
  then neither checked nor counted), `POST /passkeys` and
  `DELETE /passkeys/:id`;
- the caller: `POST /session/confirm/challenge` wants a user, so a
  LAN caller with no session is 403 `user_required`;
- the body's `credential`: `POST /session` and
  `POST /session/invite/passkey` read it first, and a body whose
  `credential` is no JSON object is 422 `credential_missing`; with
  one, 404 `passkey_off`, before the invitation's token is looked up
  and before any proof beside it is checked or counted;
- the invitation: `POST /session/invite/challenge` finds it first
  (404 `invitation_closed` for none open), then refuses a link its
  user cannot spend (403 `recovery_unavailable`, an app no list
  names);
- the invitation, then `recovery_unavailable`, then `passkey_none`
  where `passkey_off` would be: the key challenge
  (`POST /session/invite/key/challenge`) finds the invitation first
  (404 `invitation_closed` for none open), then refuses a link its
  user cannot spend (403 `recovery_unavailable`, an app no list
  names, which its user holds), then answers 403 `passkey_none`
  where no passkey is given, as where its link asks none;
- the pending token: the second step's challenge
  (`POST /session/second/challenge`) reads it first (404
  `pending_closed` for none open), then answers 403
  `confirmation_required`, naming the kinds the pending sign-in
  takes, where passkey is not among them, as it never is where no
  `passkey` is given.
