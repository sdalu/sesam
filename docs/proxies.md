# Proxies and who is calling

Back to the [README](../README.md).

## The caller behind proxies

```ruby
Sesam::Forwarded.fors('for=192.0.2.60, for="[2001:db8::17]:4711"')
# => ["192.0.2.60", "2001:db8::17"]
```

### What a hop may hold

A comma or a semicolon inside a quoted value splits nothing, and a hop
whose element is malformed (an unterminated quote, a parameter twice),
or whose address is followed by anything but a port (digits, or an
obfuscated `_name`), names no address (`""`), as one without a `for`
does. A hop holding bytes that are no text names none either, and the
hops after it are read all the same.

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

### Listing the proxies

`proxies` is said wherever a `session` or a `lan` is given: the
addresses or networks of the proxies clients come through, `[]` where
they connect directly. Left out, the Settings is refused at boot, since
sesam sees no difference between a proxy it was not told of and a
client. Such a proxy counts as every client behind it: a stranger's
twenty wrong passwords (`sign_in_by_peer`) refuse everyone, and on the
LAN each caller it forwards is a LAN caller. A proxy on the same host
is one too, at `127.0.0.1` or `::1`. An application taking API keys
alone counts nothing by address, and says none.

An address listed is believed whoever connects from it. With
`127.0.0.1` or `::1` listed, that is every program of the host that can
reach the application: one writing `Forwarded: for=192.0.2.9` is that
LAN caller, and one writing another address at each try guesses a
password without end, failures being counted by name and address
together, with no `lan` as well. Listening on `127.0.0.1` keeps other machines out, not
other accounts, and a unix socket is no better by itself, as a server
may report its callers at `127.0.0.1` too (Puma does). Where not every
account of the host is trusted:

- listen on a unix socket, in a directory that only the application's
  account and the proxy's can enter (the application's, the proxy's
  group, mode 0750; 2750 on Linux, for the socket to take that group),
  never in `/tmp`;
- leave the socket itself closed to other accounts: Puma's is open to
  all unless told (`bind "unix:///var/run/app/web.sock?umask=0007"`).

sesam checks neither: it is not told where the server listens.

### Writing Forwarded at the proxy

Every proxy listed in `proxies` must write Forwarded itself: the one
the client reaches replaces any the client sent, and one behind it
appends to what that one wrote. In nginx, at the proxy the client
reaches:

```nginx
proxy_set_header Forwarded "for=$remote_addr;proto=$scheme";
```

Write it in each `location` that has a `proxy_set_header` of its own:
nginx takes none of an outer level's there, and the client's own Forwarded
would then pass, to be believed.

In Apache (2.4.10 or later, with `mod_headers`), `set` replaces what the
client sent, where `append` would keep it:

```apache
ProxyPreserveHost On
RequestHeader unset X-Forwarded-For
RequestHeader unset X-Forwarded-Host
RequestHeader unset X-Forwarded-Proto
RequestHeader unset X-Forwarded-Scheme
RequestHeader unset X-Forwarded-Ssl
RequestHeader set Forwarded "expr=for=%{REMOTE_ADDR};proto=%{REQUEST_SCHEME}"
```

The X-Forwarded-* a client sent go too: Rack reads a scheme and a host
in them, and one that reached the application could have that client's
own sign-in refused. In nginx each is removed by an empty value
(`proxy_set_header X-Forwarded-Host "";`).

Leave the client's `Host` out of it: no `host=%{HTTP_HOST}`. It is the
client's text, and Forwarded is trusted: a `Host` of `a,for=192.0.2.9`,
copied there, ends the hop and writes another, and the caller is then
`192.0.2.9`, admitted as the LAN where that is one of its addresses.
`ProxyPreserveHost` passes the host on in `Host`, where it can say nothing
else. nginx's `$http_host` is that same text. Apache adds
X-Forwarded-For itself, which agrees with the line above.

A proxy that must send another `Host` on says the public one in
Forwarded, written out: `;host=app.example.org` at the end of the line.
Not `host=%{SERVER_NAME}`: under `UseCanonicalName Off`, Apache's
default, that name is taken from the client's `Host`.

A second Apache behind the first (`198.51.100.10` here) appends its
hop to what that one wrote, and treats any other caller as the first
does:

```apache
<If "-R '198.51.100.10'">
    RequestHeader append Forwarded "expr=for=%{REMOTE_ADDR}"
</If>
<Else>
    # the first proxy's RequestHeader lines above, unset and set
</Else>
```

It appends `for` alone: the scheme and the host are read from the
rightmost hop that says them, and its own `proto=http` would hide the
`https` the client came by. Nor does it remove the X-Forwarded-For the
first one wrote: its own address alone there would name no client, a
conflict ([X-Forwarded-For](#x-forwarded-for)).

A proxy that passes the client's header through makes that header
trusted: its rightmost `for`, the caller, is then the client's to
write (a LAN address, to be admitted as the LAN), and so are its
`proto` and `host`, which say the scheme and the host the request
came by.

### Upgrades

A proxy serving a WebSocket forwards `Upgrade` where the client sent
it, and only there. sesam checks a request carrying one as a write
([Same origin](fronts.md#same-origin-admission-and-the-caller)): set
on every request (`proxy_set_header Upgrade websocket;`), a link
followed from another site is refused, 403 `cross_origin`. In nginx
the client's own is passed on, and none where it sent none:

```nginx
proxy_http_version 1.1;
proxy_set_header Forwarded "for=$remote_addr;proto=$scheme";
proxy_set_header Upgrade $http_upgrade;
proxy_set_header Connection $connection_upgrade;
```

`$connection_upgrade` being a `map` of `$http_upgrade`: `upgrade`,
or `close` where it is empty. Forwarded is written again here, and so is
any other line the `server` level sets (`Host`, each X-Forwarded-*
emptied): a `location` with one `proxy_set_header` inherits none.

A proxy ending TLS also says the scheme, `proto=https` in Forwarded
(above) or `X-Forwarded-Proto: https`; `wss` is read as `https`.
Chrome sends no `Sec-Fetch-Site` on a WebSocket's handshake, whose
`Origin` alone is then compared with the scheme and the host the
request came by. Told no scheme, sesam reads `http`, the page's
`Origin` says `https`, and the application's own WebSocket is refused,
403 `cross_origin`, though its other writes pass (the passkeys'
origin, where one is configured, passes all the same).

### X-Forwarded-For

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

## Who is calling

```ruby
SESAM = Sesam::Settings.new(
    store: Sesam::SequelStore.new(db),  # or a callable yielding a store
    lan: ["192.0.2.0/24"], proxies: ["127.0.0.1"],
    api_keys: true, sign_in: %w[password passkey],
    session:, fresh_for: 600, passkey:, reserved: %w[root], app: "app",
    invitation: { sessions: :end, keys: :drop, passkeys: :drop,
                  password_on_passkey: :drop }
)
found = SESAM.access.caller_for(env)
found.verdict  # :credential, :lan or :refused
found.name     # "alice", "lan:192.0.2.9", "app:warm"
```

[examples/lan-and-keys](https://github.com/sdalu/sesam/tree/v0.15.0/examples/lan-and-keys)
runs a LAN and API keys behind a proxy. It names the hosts it answers
under, as every deployment does: `set :host_authorization,
permitted_hosts: ["app.example.org"]`, the deployment's own hosts in
place of that one. Outside development Sinatra permits every host unless
told, and `sesam.same_origin!` takes the request's `Host` for the
application's own ([Known shortfalls](../README.md#known-shortfalls)); a
host not listed, in `Host`, `X-Forwarded-Host` or `Forwarded`, is
refused (403) before any route or filter runs, from the LAN too. The
proxy the client reaches answers those hosts alone and replaces the
forwarded headers the client sent rather than pass them on ([The caller
behind proxies](#the-caller-behind-proxies)).

### The order of decision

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

### What a spent invitation does

What a spent invitation does to the account it resets is said by
who issued it, each in a policy of its own:

- `invitation`, an administrator's (`Users#invite`), wanted wherever
  `sign_in` names a way in and refused where it names none, where one
  kept from before then opens nothing;
- `recovery`, a link asked for from the sign-in screen
  (`POST /session/recover`), off where not given: a link mailed while
  it was on then opens nothing, refused at each request and not
  revoked: it opens again if recovery returns within its lasts (at
  most a day), and while open it blocks a new ask.

  To revoke them, once every process serves with recovery off and
  their outboxes have drained, run
  `settings.with_users(&:revoke_recovery_links!)` (every recovery
  link of the store, an administrator's invitation kept).

Such an invitation or link is refused at its check, its challenge and,
where the route is on, its spend, as a token that opens nothing is
(404 `invitation_closed`, a failed lookup), before any proof guarding
it is asked.

Each policy is a Hash of Symbols naming every field the rest of the
settings can answer, and no other: there are no defaults, so that what
an account loses is always written where it is decided.

```ruby
invitation: { sessions: :end, keys: :drop, passkeys: :drop,
              totp: :drop, password_on_passkey: :drop },
recovery: { lasts: 3600, sessions: :end, keys: :drop,
            password_on_passkey: :drop }
```

- `sessions`, `:end` or `:keep`: whether the user's other sessions
  end; always said.
- `keys`, `:drop` or `:keep`: their API keys, said where `api_keys`
  is true. Dropped, a key that leaked stops working with the account
  recovered. Kept by a recovery link, a forgotten password stops no
  program its user runs: for keys that only an administrator makes,
  who removes one that leaked.
- `passkeys`, `:drop` or `:keep`: their passkeys, said where a
  `passkey:` is given, and never by `recovery` where `second` names
  `passkey`: a passkey asked second is a second factor, which the
  mailbox must not take off. An administrator's invitation that
  keeps them keeps a thief's too, which would undo the reset: the
  suggestion above drops them, every device registering again. Kept
  where `second` names `passkey`, they are asked at the next sign-in
  still: a user who lost their security key, the invitation spent on a
  password, is asked the lost key again, and needs an administrator to
  remove it (`Sesam::Passkeys#clear`, then the invitation), or a
  policy that drops them.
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
  Dropped, a password that leaked goes with the reset, and one that
  was forgotten opens nothing for whoever finds it: a user who still
  knows theirs signs in with it, and needs no link. Kept, a user
  who spends the link to add a device need not set one again, but a
  password that leaked still signs in, and one whose mailbox someone
  else reads goes on signing in by it, noticing nothing.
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
user's name: the fifth within the throttle's window withdraws the
invitation (404 `invitation_closed` after), while after fewer a window
passing gives five more, as at a sign-in's second step; the owner's own
sign-in is not locked by them. The mailbox alone then sets no way in
that signs in past the app. A mailed code is not asked (the mailbox
again).

Where `second` names `passkey`, a recovery link asks a user holding a
passkey (a security key included) an assertion of it too:

- Spent on a password, it takes every kind held in one body, the
  assertion in `key`, over the challenge
  `POST /session/invite/key/challenge` (`{ token }`) answers, the
  user's credential ids offered and possession enough, as at a second
  step (403 `passkey_none` where the link asks none).
- Its challenge and its field are its own, apart from a passkey the
  spend registers (`credential`).
- None given, 403 `confirmation_required` (`by: "passkey totp"` where
  both are held, `field: "key"`); a wrong one, 403 `second_refused`,
  counted as a wrong code is, its challenge spent.

Nor does a recovery link add a passkey beside one held:
`POST /session/invite/challenge` and `POST /session/invite/passkey`
answer 403 `recovery_passkey_held`, the link still open for a
password, since a passkey signs in alone, past the password and the
key. A recovery link there never replaces a lost passkey: an
administrator's invitation whose policy drops them (`passkeys: :drop`)
does, and one that keeps them does not. A user holding none is asked
none, and may still spend the link on a passkey.

What a user holds of a kind the settings no longer declare (an app
where no list names `totp`, passkeys with no `passkey:` given, API
keys with `api_keys` false) an administrator's invitation drops, so
that it does not come back once the kind is declared again. A recovery
link is refused while its user holds an app it cannot ask (403
`recovery_unavailable`, `by: "totp"`, at the check and at the spend,
the link still open): the mailbox alone never takes it off, and an
administrator's invitation is the way.

### Freshness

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

### What a caller may present

These settings say what a caller may present or be asked, each as
given and none worked out from the objects given:

- `api_keys` (false by default): whether a Bearer key is a way in;
- `own_keys` (false): whether a user signed in lists, makes and removes
  their own keys ([Managing API keys](routes.md#managing-api-keys)); where
  it is false, an administrator hands them out;
- `sign_in` (none by default): the kinds a browser signs in with,
  among `password` and `passkey`, in the order a sign-in screen
  offers them;
- `sign_in_named` (false): whether a password sign-in takes an address
  in place of a login ([Signing in by an
  address](hooks.md#signing-in-by-an-address));
- `passwords` (`:kept`): whether sesam keeps the passwords, or asks
  another for each, a directory say (`:asked`: [Passwords kept
  elsewhere](hooks.md#passwords-kept-elsewhere));
- `second` (none): the kinds that may be asked after a first proof,
  among `passkey`, `totp` and `code`, in the order given, where the
  application says (`second_by`, in
  [hooks.md](hooks.md#replies-and-hooks));
- `confirm_only` (none): kinds among `passkey`, `totp` and `code`
  that confirm a change and neither sign in nor are asked second.

Whatever any of the three lists names confirms a change, and nothing
takes a kind out of that set.

### What each kind wants

A passkey that `sign_in` does not name registers but signs no one in
(`POST /session/challenge` is 404) and spends no invitation. What
each kind wants:

- `passkey` wants `passkey:`;
- `totp`, an authenticator app, wants `totp:` (a
  `Sesam::Totp.new(secret, issuer:)`, its secret 32 bytes or more
  kept as a session's is, and its own: the apps' secrets are sealed
  under it, and rotating a session's secret leaves them be);
- `code`, a code the application sends (`send_code`), is asked only
  where the application names it.

A list naming anything wants a session, and `passkey` in `second`
wants `password` in `sign_in`: a passkey asked second is asked only
after a password. What a spent invitation does to an app is its
policy's `totp` (above).

[examples/totp](https://github.com/sdalu/sesam/tree/v0.15.0/examples/totp)
runs an app set up, confirmed, and asked at sign-in.

### A second proof

A sign-in can ask a second proof after the first, where the
application says (`second_by`, in
[hooks.md](hooks.md#replies-and-hooks)): by default, after a
password, any kind in `second` that the user can give (a passkey
they registered). A passkey asked after a password, in three calls:

```text
┌─────────┐                                ┌─────────────┐
│ Browser │                                │ Application │
└────┬────┘                                └──────┬──────┘
     │                                            │
     │  POST /session/password {name, password}   │
     │───────────────────────────────────────────►│
     │                                            │
     │        202 {name, second, pending}         │
     │◄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄│
     │                                            │
     │  POST /session/second/challenge {pending}  │
     │───────────────────────────────────────────►│
     │                                            │
     │            a passkey's options             │
     │◄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄│
     │                                            │
     │ POST /session/second {pending, credential} │
     │───────────────────────────────────────────►│
     │                                            │
     │   the session, its how password+passkey    │
     │◄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄│
     │                                            │
```

In steps:

1. The first then answers 202, `{ name, second, pending }`, and no
   session:
   - `second` the kinds any one of which completes it;
   - `pending` a token lasting ten minutes (`Tokens::PURPOSES`,
     `second`), ended with the user's sessions.
2. `POST /session/second/challenge` `{ pending }` answers a passkey's
   options, offering the user's own credentials.
3. `POST /session/second` `{ pending, credential }` (or `totp`, the
   app's code, or `code` with `sent`, a mailed one's token from
   `POST /session/second/code` `{ pending }`) gives the session, its
   `how` the pair (`password+passkey`), and spends the token, the
   token and the second proof spent in one transaction: of two
   completions at once, the loser is 404 `pending_closed`, not
   counted, and spends nothing of its proof (but inside a transaction
   the application opened around the request, which keeps it spent).

What it refuses:

- A body giving none of `second` is 403 `confirmation_required`
  (`by`: the kinds), not counted;
- a wrong one 403 `second_refused`, counted by name and address (5)
  and by name (5), which a password does not lift;
- where the application asks what the user cannot give, 403
  `second_unavailable`, at every sign-in: an invitation, which enrols
  no app, does not help. `second_by` answers kinds of `usable` alone
  ([An app wanted of
  everyone](hooks.md#an-app-wanted-of-everyone)).

### Refused settings

These are refused:

- a setting not in `Settings::DEFAULTS`;
- networks that do not parse;
- a `session` or a non-empty `lan` without `proxies` given (`[]` says
  clients connect directly: a proxy left out counts every client as
  itself, and on the LAN passes each as a LAN caller; [Listing the
  proxies](#listing-the-proxies));
- a passkey without a session;
- a `store` that is neither a store nor a callable yielding one (a
  database given bare among them; a callable is entered once at a
  time by a confirmation, which reads everything it checks in the one
  store it yields). A callable is not tried at boot, which would open
  the store: one that returns without yielding (`-> { store }`, where
  `->(&block) { block.call(store) }` is meant) is a `Sesam::Error` at
  each use, and what it returns is never read;
- an `app` that is not ASCII letters, digits and `-` from a letter
  (it names a header, a realm and an env key);
- `api_keys`, `own_keys`, `own_sessions` or `sign_in_named` neither true
  nor false;
- `own_keys` true where `api_keys` is false or there is no `session`;
  `own_sessions` true where there is no `session`;
- `sign_in_named` true where `sign_in` names no `password`;
- `passwords` neither `:kept` nor `:asked`, or `:asked` where `sign_in`
  names no `password`; and with `:asked`, `invitation` or `recovery` where
  `sign_in` names passwords alone, and `recovery` where `second` names
  `passkey` (a link would set nothing for who holds one);
- a role list that is not an Array of Strings (a bare String among
  them), that names a kind twice or one that cannot play its role
  (`totp` in `sign_in`, `password` in `second` or `confirm_only`,
  `fresh` or `key` anywhere);
- a kind in `confirm_only` that another list names;
- a list naming anything with no session;
- `second` or `confirm_only` naming anything with `sign_in` empty;
- `second` naming `passkey` alone where `sign_in` does too (a second
  proof is never the first again);
- `api_keys` false with `sign_in` and `lan` empty (nobody is ever
  admitted);
- a list naming `passkey` with no `passkey` given (nothing the
  sign-in header advertises answers 404);
- `reserved` that is not an Array of Strings;
- a `cookie_path` not a path from `/` of a URI path's characters but
  `;` and `,` (Rack writes it into Set-Cookie as given), or holding a
  `.` or `..` segment (which no browser asks for: `Session`'s cookies
  refuse the same path, an ArgumentError);
- a `cookie_path` other than `/` with a session whose cookie or
  ceremony is named `__Host-`, as both are unless the application names
  them: a browser would drop them
  ([The cookies' names](sessions.md#the-cookies-names));
- a passkey given that no list names or that is not a
  `Sesam::Passkey`;
- a `session` not a `Sesam::Session`;
- a `throttle` or `recovery_daily` not answering `attempt!`,
  `release!`, `retry_in`, `clear!` and `clear_prefix!`, or the two being
  one counter, or one file's (a `SharedThrottle` refuses its file by
  itself: [Several processes](limits.md#several-processes));
- a `throttle` without a `window` of ten minutes at the least where a
  list names `code` (a mailed code's life, so its guesses are counted
  while it lives);
- a `totp` given where no list names `totp`, or none (no
  `Sesam::Totp`) where one does;
- `fresh_for` missing where a session is given, given where none is,
  not a whole number of seconds more than 0 or past the session's
  `lifetime` (no proof is older than its session);
- `invitation` or `recovery` not as said above;
- `passkey` in `second` with no `password` in `sign_in`.

### The caller, in order

The caller is, in order:

1. the user a Bearer key or a session names (a key only where
   `api_keys` is true, a query string never);
2. a LAN caller, named for the user known at that address if any (a
   name, not a proof);
3. a request carrying `app.internal` in its env, which no HTTP
   request can set;
4. else refused.

The Bearer scheme is read whatever its case.

### Behind proxies, in short

Behind `proxies` the caller is the rightmost Forwarded hop that is no
proxy, each proxy listed writing Forwarded itself, never passing the
client's on ([The caller behind proxies](#the-caller-behind-proxies)).
X-Forwarded-For alone never admits, and is read only to check
Forwarded:

- from a trusted proxy, naming another caller or none it is a
  conflict, which withholds the LAN and refuses what counts an
  address (400 `forwarded_conflict`);
- and from a LAN peer no proxy either header withholds the LAN.

### IPv4 addresses written as IPv6

An IPv4 address a dual-stack socket reports as `::ffff:a.b.c.d` is
that IPv4 address, for the networks, the throttle and a user's LAN
addresses alike (`Users#address!` keeps it as the IPv4), and so is an
entry of `lan` or `proxies` written so (`::ffff:192.0.2.0/120` is
`192.0.2.0/24`). An IPv6 network holding every such address (`::/0`)
is refused: it would match no IPv4 peer.

### Link-local IPv6 addresses

A peer at a link-local address (`fe80::/10`) is reported with the
interface it is on, `fe80::aa%em0`, and a user's address is matched
whole: `Users#address!` refuses one given without its interface, a
`Users::Error` (`address_link_local`) saying to write
`fe80::aa%IFACE`.

An entry of `lan` or `proxies` inside `fe80::/10` names its interface
too, and matches the peers of that interface alone:

```ruby
lan: ["192.0.2.0/24", "fe80::%em0/64"], proxies: ["fe80::1%em0"]
```

- Without one (`fe80::/64`) it is refused (`Sesam::Networks::Error`):
  every link has the same addresses, and it would admit the neighbours
  on each. Write one for each interface.
- An interface on any other network (`2001:db8::%em0/32`) is refused
  too: a peer's is told for a link-local address alone, so the entry
  would match no one.
- A network wider than `fe80::/10` holding it is taken as written, and
  matches a link-local peer of any interface.

