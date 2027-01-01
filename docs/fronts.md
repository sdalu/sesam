# The fronts

Back to the [README](../README.md).

sesam's routes and its gate stand in front of an application through
one of three fronts, each a require of its own over the shared layer
(`sesam/web`, Rack alone):

- Sinatra's: `sesam/web/sinatra_extension`,
  `Sesam::Web::SinatraExtension`;
- bare Rack's: `sesam/web/rack_middleware`,
  `Sesam::Web::RackMiddleware`;
- Roda's: `sesam/web/roda_plugin`, `Sesam::Web::RodaPlugin`.

Each is given the same three objects, `settings:`, `hooks:` and
`replies:` ([hooks.md](hooks.md#replies-and-hooks)), makes of them one
`Sesam::Web::Endpoint`, checked at boot, and hands the application the
request's `Sesam::Web::Api`:

- `sesam` in a Sinatra route;
- `env["sesam.api"]` in a Rack application;
- `r.sesam` in a Roda tree.

examples/minimal, examples/rack and examples/roda run the same sign-in
on each, the other examples on Sinatra; one suite
(test/front_contract.rb) asks the same answers of all three.

## Sinatra

`require "sesam/web"` is the shared layer, which needs Rack alone;
`sesam/web/sinatra_extension` is its front for Sinatra, and requires
`sinatra` itself.

config.ru runs the application through
`Sesam::Web::SinatraExtension.bind(App, settings:, hooks:,
replies:)`, its last line:

- `settings:` the `Sesam::Settings`;
- `hooks:` the application's hooks (a `Sesam::Web::Hooks`,
  [hooks.md](hooks.md#replies-and-hooks); sesam's own by default);
- `replies:` how answers render (a `Sesam::Web::Replies`; sesam's JSON
  by default).

It makes of them a `Sesam::Web::Endpoint`, whose constructor checks
them all at boot (the hooks as said in
[hooks.md](hooks.md#replies-and-hooks)) and freezes them, checks the
class, and publishes the Endpoint on that class alone; it returns the
application itself.

Anything it refuses raises `Sesam::Web::BindError` there, a
`Sesam::Error`, saying so, and leaves the class unbound. Bound again,
a class is checked anew, its Endpoint taken away first, before its
arguments (an unknown keyword, or no `settings:`, an ArgumentError). A
class never bound, a subclass of a bound one among them, serves none
of sesam's routes nor its helper: each raises `Sesam::Web::BindError`
(a 500).

`hosts` are the hosts it answers under (examples/minimal takes
APP_URL's), named as every deployment names them: outside development
Sinatra permits every host unless told
([Who is calling](proxies.md#who-is-calling)). The Settings names the
proxies its clients come through, `proxies: []` for none
([Listing the proxies](proxies.md#listing-the-proxies)).

### Public pages

A request for one of sesam's routes is the Endpoint's; every other is
gated before the application, always (`same_origin!`, then
`admit!`), by the middleware registering mounts, before any filter,
route or `public/` file of the application's: a refusal there is
sesam's answer whole, and nothing of the class runs. That middleware
is the class's first, whatever the order of `use` and `register`: one
the class used before registering, or inherits from a parent class,
runs behind the gate, never in front of it (Sinatra's own, such as
Rack::Protection, stays outside it). The application
writes no gate of its own, and nothing in it is open to all: a page
that must answer a caller not signed in (a recovery link's landing
page) is another application, mounted beside it in config.ru with
`map`, which sesam does not gate:

```ruby
map("/welcome") { run WelcomePage }
run Sesam::Web::SinatraExtension.bind(MinimalApp, settings:)
```

### Sinatra's own protections

Sinatra's own protections stay as Sinatra sets them, but one, which
every example turns off (`set :protection, except: :json_csrf`):
JsonCsrf answers a JSON reply to a cross-site request carrying no
Origin with a text/plain `403 Forbidden`, in place of what sesam
said, its own 403 `cross_origin` among them. `sesam.same_origin!`
refuses a cross-site write already (below). sesam does not change
Sinatra's defaults itself.

## Rack

`use(Sesam::Web::RackMiddleware, settings:, hooks:, replies:)` makes
the Endpoint as the stack is built, so that a configuration sesam
cannot serve stops the boot (`Sesam::Web::BindError`).

The parentheses are needed: Ruby reads a `settings:` ending a line
without them as taking the next line for its value, so `use
Sesam::Web::RackMiddleware, settings:` above `run App` would pass
what `run App` returns as the settings.

A request for one of sesam's routes is the Endpoint's. Every other is
gated before the application, always (`same_origin!`, then `admit!`),
then the application called with the request's Api in
`env["sesam.api"]` (`Sesam::Web::RackMiddleware::API`), what that Api
wrote added to the application's answer.

Nothing behind the middleware is open to all: a part that must answer
a caller not signed in is mounted outside it, by a middleware before
it in the stack, or in a `map` branch of its own beside the one that
uses sesam. A `map` beside a `use` at the top of one `Rack::Builder`
is not outside: every `map` there sits behind every `use`, so such a
page is gated, and refused to a caller not signed in. The `use` goes
inside its own branch:

```ruby
map("/welcome") { run WelcomePage }
map("/") do
    use(Sesam::Web::RackMiddleware, settings:)
    run App.new
end
```

Rack checks no host: examples/rack puts
`Rack::Protection::HostAuthorization` in front of sesam.

## Roda

`plugin Sesam::Web::RodaPlugin, settings:, hooks:, replies:` is
loaded before the class is frozen (a frozen class takes no plugin,
and freezing one never configured raises `Sesam::Web::BindError`),
and makes the Endpoint then, published on that class alone: a
subclass serves nothing until configured anew.

The plugin wraps the main route: a request for one of sesam's routes
is answered before the routing tree or any before hook runs, and every
other is admitted first, so that the whole tree is gated and no route
of it can forget the gate. Middleware the class mounts with `use` is
gated too: every request but sesam's own routes is admitted before it
runs (`Sesam::Web::RodaPlugin::Admitted`).

What the plugin refuses:

- `plugin :middleware`, which serves a class through a subclass sesam
  never configured, is refused at boot (`Sesam::Web::BindError`).
- The tree reaches the request's Api as `r.sesam`, which a method of
  the application's of that name may not shadow
  (`Sesam::Web::BindError`).
- An instance `call` of the class's or of a plugin's, which Roda
  dispatches by its old API around the gate, is refused alike, when
  the class is configured, frozen or its rack app built.
- A class not configured (a subclass, or one whose configuration was
  refused) answers no request, before any plugin of its own runs, by
  its rack app or called past it (`plugin :direct_call`; there an
  `error_handler` of its own is given the `Sesam::Web::BindError`).

A route that must answer a caller not signed in (a recovery link's
landing page) is another application, mounted beside it in config.ru
with `map`, which sesam does not gate:

```ruby
map("/welcome") { run WelcomePage }
run App.freeze
```

Roda checks no host either: examples/roda puts
`Rack::Protection::HostAuthorization` in front of it.

## The request's API

What the application calls of sesam is the request's
`Sesam::Web::Api`, which a Sinatra route reaches as `sesam`, the one
helper registering adds, a Rack application as `env["sesam.api"]` and
a Roda tree as `r.sesam` (named `sesam` below):

- `sesam.admit!`, `sesam.same_origin!`, `sesam.open?`;
- `sesam.who`, `sesam.caller`, `sesam.sign_in`;
- `sesam.user!`, `sesam.fresh!`, `sesam.confirm!`;
- `sesam.link`, `sesam.token`, `sesam.spend!`, `sesam.tell`;
- `sesam.refuse` (a refusal by one of sesam's codes);
- `sesam.body` (the request's body, read once, from its start);
- `sesam.answer` (an answer rendered as sesam's are);
- `sesam.settings` (the Endpoint's Settings).

`sesam.refuse(429, :too_many_tries, seconds: 7)` answers sesam's refusal
whole, with none of the application's headers: a `Retry-After` it sets
is not sent, as one of sesam's own limits is. The page reads the wait in
the body (`values.seconds`).

`sesam.body` rewinds `rack.input` before its read and after it, so
that the application reading the body (`request.body.read`) before
sesam, or after, reads it whole. An input that cannot rewind (no
`rewind`) is read from where it stands: what the application read of
it first is missing from `sesam.body`, and what sesam read is gone
for the application.

bind refuses an application whose own `sesam` would shadow that
helper, and one keeping a method named `sesam_`, which no sesam calls:
sesam's routes are objects of sesam's own, and a method of the
application's named `answer` or `refusal` is its own.

## Refusals and exceptions

A refusal is sesam's own `Sesam::Web::Refused`, raised, so that it
rolls back the transaction it crosses, and no framework's error
class. Wherever it is raised in a request's life (the gate, a route,
a filter or a hook before or after it, an error block), every front
answers it as sesam's refusal.

That answer is sesam's whole: the refusal's status, the media type
and body the Endpoint's renderer gives it, `Cache-Control: no-store`,
and only the headers the refusal owns (the gate's `WWW-Authenticate`,
the limits' `Retry-After`, a ceremony's cookie dropped, one a
refusal spends alone as it is made included). Those travel
with the refusal itself: one raised in a before filter keeps its
`Retry-After`, and one the application rescued gives none to the
refusal that follows. No write of the application's reaches it, made
before the refusal or after it: a `sesam.sign_in` before a
`sesam.user!` that refuses sets no session cookie on the 403, nor
does one an after filter or hook makes, with or without a middleware
the class uses.

- On Sinatra it is answered before Sinatra handles it as an exception
  (a 500, its exception page in development), and no error block of
  the application's runs over it. One an after filter raises once an
  error block answered, which Sinatra would ignore, is answered too.
- On Roda it is answered before `error_handler` sees it, raised in the
  tree, in an after hook (one run on `error_handler`'s answer
  included) or in a `class_level_routing` route alike. The after
  hooks, which still run on it as on the answer of a sesam route,
  change nothing of either: sesam's answer reaches the client as sesam
  made it. A refusal an after hook raises is the exception: it is
  answered in place of sesam's answer, whatever that was (below).
- On both, a middleware the class uses changes nothing of it either:
  a cache policy it sets over the refusal's no-store never reaches
  the client.

What a request writes through its Api (a cookie a `sign_in` set, a
status, a header, the Content-Type of an `answer`) reaches the answer
at one place, the end of the front's dispatch of the application:
Sinatra's instance dispatch (its `call!`, past every filter and error
block), Roda's outermost dispatch (past every after hook), and on
bare Rack the call of what stands behind `RackMiddleware`. A write a
middleware makes past that end is its own. A sign-in's cookie waits
for the commit of the store's transaction it is made in: one
rolled back before the answer is made gives no session (the
transaction, or a savepoint of the application's on SequelStore,
that made it), and one still open as the answer is made (an
application's transaction around the request, which commits once the
answer is made) gives it to that answer.

An application may put a transaction of its store's around the whole
request (a Rack middleware calling the application inside
`store.transaction`). Inside it sesam admits:

- what only reads (the gate, `GET /session`, a list);
- a sign-in, by its first proof, its second or a one-shot link;
- signing out;
- `sesam.sign_in`, and `sesam.spend!` without `kind:`.

A refusal of any of these is answered inside the transaction, which
goes on: its commit keeps what was written before the refusal (a
passkey's challenge spent by a wrong answer, a token spent by
`sesam.spend!` whose block then refused). `sesam.confirm!`,
`sesam.spend!` given `kind:` and every change of a way in or of a
user's sessions (sesam's own routes for them, an invitation's spend
among them) raise `Sesam::Error` there: each is a transaction of its
own, whose refusal must undo it whole.

A request is dispatched once, through one front. The outermost front
records the dispatch in the env before any middleware of its own
runs, so that every copy of the env passed on from there
(`env.merge`, `env.dup`) shares the record, and any second dispatch
of the request raises `Sesam::Web::AnswerError` naming what was
dispatched again, before it runs anything: a Sinatra route calling
`call(env)`, a Roda class called from its own route or a Roda child
mounting its parent with `r.run`, an application behind a sesam of
its own handed the request (or a copy of its env) by another's, two
sesam applications under one `Rack::Cascade`, a middleware retrying
the request or calling the stack twice, the same front called twice
on one env. The error is raised again where the outermost dispatch
ends, so that no answer carries a write of the request, a route
rescuing it included. A class registering sesam over a parent that
did is one dispatch. Applications that would hand a request to one
another are mounted side by side (`map`), each answering its own
paths. On bare Rack, applications that try a request in turn are one
`RackMiddleware` in front of a `Rack::Cascade` of them, none gated of
its own: one dispatch, which keeps the cascade's fall-through (the
second answers what the first answers 404), each reading the same
Api:

```ruby
use(Sesam::Web::RackMiddleware, settings:)
run Rack::Cascade.new([Pages, Api])
```

A middleware outside the
outermost front that hands distinct copies of an env no front saw yet
hands sesam two requests, each recorded apart.

When that dispatch ends normally (a return, a halt, a redirect, a
`pass`, Sinatra's own 404 for a request no route answers), every
write reaches the answer that leaves it, one an after filter or hook
makes included, and no filter or hook drops one. When an exception
leaves it, none does, whatever a middleware or the server makes of
the exception: a route that called `sesam.sign_in` before it raised
answers its 500 with no session cookie, the 500 of a middleware
rescuing it included. A `Sinatra::NotFound` the application raises is
such an exception, as is one an application's own `route_missing`
raises; the one Sinatra raises itself for a path no route matches,
or a `pass` to no later route, is not, a class registering sesam over
a parent that did included. On bare Rack the
body of an answer with no body (a 204) is closed before the writes
are applied, so that what its close writes reaches the answer. A
101's body is kept on every front: it is the application's side of an
upgraded connection (a WebSocket's), which the server hands it.

An exception Sinatra or Roda handles inside the dispatch replaces the
answer: what the request wrote before it is dropped, and what the
error block (Sinatra's, Roda's `error_handler`) writes itself reaches
its answer, a halt of it included. A filter or a hook that raises
takes back what it wrote, even where its framework answers still: a
Sinatra after filter's exception once an error block answered, a
Roda after hook's on `error_handler`'s answer.

Any other exception raised in one of sesam's routes is not sesam's to
answer:

- On Sinatra and bare Rack it leaves sesam's middleware, past every
  error block of the application's, to what stands outside it: the
  server's 500, or Sinatra's exception page in development.
- On Roda, whose plugin wraps `_roda_run_main_route` inside
  `error_handler`'s `_roda_handle_main_route`, the application's
  `error_handler` sees it.

No front leaves an entity header of sesam's (the Content-Type of a
`sesam.answer`) on an answer at a status Rack allows none on (1xx,
204, 304): a 304 the application's route halts to an `If-None-Match`
carries none.

An answer the application keeps and answers to every caller (a
constant it halts with, or an application `r.run` calls) stays as it
was, frozen or not: what a request writes goes over a copy of its
headers, so that one caller's cookie never reaches the next.

What the application's code makes sesam unable to answer is a
programming error, `Sesam::Web::AnswerError`, never handled case by
case, and these are its limits:

- A renderer (`Replies#answer`, `#refusal`) renders and writes
  nothing: a write through its Context's `api` (a `sign_in`, a
  cookie) raises `AnswerError` naming it, as it is asked, a sign-in
  whose cookie would wait for the commit of a transaction the
  application holds open around the renderer included.
- A request dispatched again (above) raises `AnswerError` before the
  second dispatch runs, on sesam's paths too: the writes the request
  still holds are taken back, and no refusal kept is answered in
  place of what leaves. An answer the first dispatch already handed
  to a middleware that keeps it carries what that dispatch wrote:
  what left the front is not sesam's to take back. An Api used once
  its request's dispatch ended, on every front (one a middleware or a
  renderer of sesam's own route kept past it, or a streamed body's)
  still reads: `settings`, `open?`, `who`, `caller` and `body` answer
  as the dispatch had them. Any other call raises `AnswerError`
  naming it, not a refusal.
- A refusal the refusal's renderer raises, or the close of a body
  sesam discards (one a refusal replaces), is `AnswerError`, not
  answered as a refusal. It leaves the front as any exception does,
  none of the request's writes with it: on Sinatra and bare Rack to
  what stands outside sesam's middleware (the server's 500); on Roda
  to `error_handler` where it is raised inside the main route (a
  refusal rendered there), and to what stands outside past it (a
  close).
- sesam closes a body it discards once, as it decides the answer, out
  of Sinatra's reach, which would ignore what an after filter's close
  raises once an error is set. The body of a 204 or a 304 Sinatra
  closes itself as it finishes the answer: a refusal its close raises
  is `AnswerError` too, the body closed once. A
  body the server closes once the answer left (a stream) is not
  sesam's: a refusal its close raises reaches the server as an
  exception, the status already sent. A refusal is decided before
  the stream is returned.
- An after filter or hook that raises once sesam made a refusal (or,
  on Roda, any answer of sesam's) leaves it standing: Sinatra ignores
  an after filter's exception once an error is set, and on Roda the
  answer stands, the exception written to `rack.errors`, no
  `error_handler` block run over it, whatever classes `error_handler`
  rescues (none loaded included). An error block's refusal on Sinatra
  is kept before the after filters run: a halt or a redirect of
  theirs does not replace it. A refusal they raise does: a later
  refusal is answered in place of the earlier, on Sinatra over a
  route's or an error block's refusal, on Roda over any answer of
  sesam's (a 401, a sign-in's or a sign-out's answer), which loses
  what that answer set: the 401's challenge, the sign-in's cookie, the
  sign-out's dropping of the session cookie, which the browser keeps. On bare Rack a middleware behind
  `RackMiddleware` that raises as the refusal passes through it
  replaces it: the exception leaves the front, the server's 500 in
  place of the refusal.
- A filter or hook that raises takes back what its whole run wrote:
  Sinatra runs a class's after filters as one run, Roda its after
  hooks, so a sign-in an earlier one made is taken back with the one
  that raised.
- On Roda, an `initialize` of the application's runs before the
  dispatch is recorded: a class called twice on one env runs it twice
  before the `AnswerError`, and a refusal it raises (`r.sesam.user!`
  there) leaves the front unanswered, its Api not ended.
- On Sinatra, a refusal an application's own `call!` raises before its
  `super` (a body refused, read through `Body.kept`) is a
  `NoMethodError`, Sinatra having no response yet.
- On Sinatra, a route calling `call!` (not `call`) on its own instance
  is taken for the nested dispatch of a class registering sesam over
  a parent that did: it runs, no `AnswerError` raised.
- On Sinatra and bare Rack, a request of sesam's own routes is not
  joined to the dispatch record: a renderer that dispatches it again
  and rescues the `AnswerError` answers as if it had not, its
  sign-in's cookie with it. Roda raises the error again.
- A transaction around the request rolled back after the answer was
  made cannot take back the cookie that answer carried: the sign-in's
  session is set though its transaction kept nothing (for a user it
  created, the cookie is refused after; for one already there, it is a
  working session).
- A transaction around the request rolled back takes back what a
  refusal inside it spent: a passkey's challenge, a mailed code's
  token past its guesses, open again until they lapse. The failures
  counted stay, the throttle being no part of the store.
- A sign-in in a savepoint rolled back is taken back by a rollback
  hook of the store's. In a transaction the application opened on its
  own Sequel, where another hook registered before it, on that
  savepoint, raises and the application rescues the error, Sequel runs
  no further hook, and the sign-in keeps its session.
- On Roda, an after hook's exception leaving the dispatch, then the
  close of a body sesam discards refusing (an `AnswerError`), leaves
  the Api not ended: one kept past it still writes.
- A ceremony's refusal the application rescues, then a second one in
  the same request: the second is answered without the ceremony
  cookie's deletion, which went with the first (its token is spent in
  the store).
- An application calling `Totps#spend!`, `Passkeys#seen!` or
  `Users#withdraw_invitation` itself, in a transaction of its own,
  then something that locks the user's row in the same one
  (`Users#held!`, `Users#remove`, a password set), takes the two rows
  in the other order than sesam's routes do, the user's first: on
  PostgreSQL or MySQL each may wait for the other, a deadlock the
  database ends by failing one. It locks the user first
  (`Users#held!`).
- An application's own route calling `sesam.confirm!` for a user
  removed since the gate admitted them raises `Users::Error`
  (`user_unknown`), a 500: only sesam's own routes answer it as the
  gate's 401.
- On Sinatra, a body a refusal displaced whose close raises stops the
  next displaced body being closed.

## sesam's own routes

sesam's own routes are mounted in front of the application, Rack
middleware registering adds with Sinatra's `use`
(`Sesam::Web::SinatraExtension::Mounted`): the Endpoint answers them
(`Sesam::Web::Endpoint#call`), and a request for one reaches no
filter, route nor error block of the application's.

They run the gate themselves: `sesam.same_origin!`, then
`sesam.admit!` unless the route is open to all (signing in, an
invitation, a link, recovery, signing out; `sesam.open?` says which).
`sesam.open?` tells a request by its verb and path alone, so that on
the application's own paths, all gated, it is false.

Their paths match exactly, a trailing slash being another path
whatever `strict_paths` says, and a HEAD is answered as its GET with
no body. An application's own route on one of sesam's verbs and paths
is never reached by that exact path; the `/keys` ones are sesam's only
where `own_keys` is true, `GET /sessions` and `DELETE /sessions/:id` only
where `own_sessions` is. On Sinatra, which decodes a path
before it matches its routes, a percent-encoded letter
(`GET /%73ession`) is not sesam's: it reaches the application's route,
admitted first as any other request of the application is.

The path matched is the one that reaches sesam. On Sinatra,
`Rack::Protection`'s `PathTraversal`, on unless `protection` is off or
excepts `:path_traversal`, runs before it and rewrites the path:
`%2e`, `%2f` and `%5c` are decoded, `\` is `/`, and empty, `.` and `..`
segments are resolved. So `//session`, `/./session`, `/x/../session`,
`/%2e/session` and `/%2fsession` are all `/session` there, answered by
sesam. On Roda and bare Rack, with no such middleware in front, each
is another path, the application's.

A proxy filtering by path (refusing `/session/recover` from outside,
say, or limiting its rate) must therefore judge the path so resolved,
not the text the client sent, or a second spelling passes it: have the
proxy normalise the path it matches and forward that one, or refuse
what is not in its normal form. sesam's own gate does not depend on
it: every spelling is gated, as sesam's route or as the application's.

### Same origin, admission and the caller

`sesam.same_origin!` refuses (403) a write a browser makes for a page
of another origin, on every route, open or not: a page elsewhere must
not drive a LAN browser into acting, nor sign it in as someone else.

- Over https the browser says so in `Sec-Fetch-Site` (Chrome not on a
  WebSocket's handshake), and only `same-origin` and `none` pass
  (`same-site` is a sibling application, not this one).
- Where it sends no `Sec-Fetch-Site` (over plain http, or that
  handshake), its `Origin` must be the request's own, scheme, host and
  port together (another port of the same host is another
  application): its `Host`, or the host a proxy says it forwarded
  (`Forwarded` or `X-Forwarded-Host`), each at the scheme the request
  came by (a proxy ending TLS says `https`; `ws` is read as `http`,
  `wss` as `https`), or the passkeys' origin exactly; `null` does not
  pass.
- A write whose `Origin` is `null` is therefore refused, 403
  `cross_origin`, over plain http: a form posted from a page that
  hides where it is (one served with `Referrer-Policy: no-referrer`)
  sends `Origin: null`, and over http on an address other than
  loopback no `Sec-Fetch-Site` with it. Over https, and on `localhost`
  or `127.0.0.1`, the browser sends `Sec-Fetch-Site: same-origin` and
  the form passes; a `fetch()` sends the real origin under every
  policy. The refusal is meant: a sandboxed frame on another site
  sends `Origin: null` too, and taking it would let another site write
  over http. A page posting forms over plain http keeps the default
  referrer policy, or `same-origin`, not `no-referrer`.
- A GET carrying a non-empty `Upgrade` is checked as a write is: a
  WebSocket's handshake is one, which a page elsewhere can open with
  the user's cookie, or from the LAN with nothing, and then write
  through. So is one whose server tells the upgrade in Rack 3's
  `rack.protocol` alone. Over HTTP/2 the handshake is a `CONNECT`,
  checked as every method but GET, HEAD and OPTIONS is. A program's (no `Origin`, no
  `Sec-Fetch-Site`), one asking `h2c` among them, passes. A proxy
  forwards `Upgrade` only where the client sent it, and the scheme
  with it, or Chrome's handshake from the application's own https page
  is refused ([Upgrades](proxies.md#upgrades)).

A proxy must therefore pass on the port the browser used, inside the
name (`Host`, `X-Forwarded-Host` or `Forwarded: host=`): nginx's
`$host` drops it, `$http_host` keeps it, and a port sent apart in
`X-Forwarded-Port` is not read.

No page can set either header, and a program sends neither and
passes. This holds for the application's own routes too, HTML forms
among them, so a LAN-trusting application needs no form token of its
own against current browsers.

A `Rack::MethodOverride` in front of sesam (Sinatra's
`method_override`) turns a POST carrying `_method` into the method it
names before sesam sees it:

- one turned into a GET (or HEAD, OPTIONS) passes, and reaches only
  what a cross-site GET reaches, the GET route;
- one turned into PUT, PATCH or DELETE is checked as that write is.

`sesam.admit!` refuses an unknown caller with a 401,
`WWW-Authenticate: Bearer realm="app"` and `X-App-Sign-In` listing the
browser's ways in (`password passkey`, empty for none, with `recover`
where a link may be asked for). A user removed while one of sesam's
routes runs for them is answered so too, whichever of its reads finds
them gone, never a 500 nor another refusal (a wrong password's 403, a
409):

- the same 401 where the caller's own user is gone;
- 404 `invitation_closed` where the route reads or spends an
  invitation;
- 404 `pending_closed` for a sign-in waiting for its second proof;
- a first proof's 403 for a wrong credential (`sign_in_refused`,
  `passkey_refused`) where it signs them in.

One removed past the last read that could tell is answered as the
route found them, and what it gave (a session, a challenge, a code)
opens nothing.

What an application's own hook raises (`second_by`) is its own, a
`Users::Error` among them, and is raised as before.

### The caller's name and session

`sesam.who` is the caller's name, a label for an audit: it names a LAN
caller known at an address (`Users#address!`) by that user's name,
without any proof, so a rule of who may asks `sesam.user!` instead.

`sesam.caller` is the caller whole (`Access::Caller`), for an
application's own rules (a change of a way in asks `sesam.confirm!`):

- `how` it came (`key`, a session's `how`, `lan`, `app`; never nil for
  a caller admitted);
- `by` whom for a marked session;
- the session's `issued` moment.

`sesam.sign_in(name, how:, by: nil)` gives the browser a session; an
application giving one on a user's behalf marks it (`how: "as"` or
`"link"`). The session is the user's that `name` finds, under the
spelling kept ("ALICE" signs in alice); a name nobody holds raises
`Users::Error` (`user_unknown`).

## Signing in as someone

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

The page reads `how` and `by` from `GET /session` to say so. The session
is the administrator's to use: it ends as theirs do, once they are signed
out everywhere, locked or removed, besides what ends the user's, and
within `marked_for`. One `by` names no user (`"root"`) ends by the latter
alone. The administrator's own session is replaced in that browser: they sign in
again after, or act from a private window.

## One-shot links

A one-shot link signs its user in once, for a guest who should not
have to invent a password, or a device the administrator hands over.

- The application's own code makes it
  (`sesam.link(name, by: sesam.who)`, a token, `Users::Error` for no
  such user), never a route of sesam's and never recovery.
- It carries it after the `#` of a link to its page, which posts it to
  `POST /session/link`.
- Spent, it gives a session marked `link`, by whom, and tells the
  application (`notify(ctx, name, :link_spent)`).
- It lasts 15 minutes (`Tokens::PURPOSES`, `link`), is spent once, and
  is withdrawn when the user's sessions are ended, or what was given
  on their behalf.

What is spent is kept in the store until it lapses and a skew past it,
so neither another process (its clock a little behind) nor a restart
opens it again.

A token carries the moment it was issued. A process refuses:

- one issued more than the skew ahead of its clock, as a session
  cookie is at the gate (it would stay fresh for as long);
- one lasting past its issue and its purpose's longest;
- one carrying no issue time.

A spend judges a lapse at the moment its transaction holds the store,
not before it waited for it.

```ruby
post("/admin/link/:name") do
    halt 403 unless admin?(sesam.fresh!) # the application's rule
    token = sesam.link(params["name"])
    sesam.answer({ link: "https://app.example.org/welcome##{token}" })
end
```

## Confirming a change

A token of the application's own purpose confirms what the
application keeps itself, a user's new mail address above all. An
address is a way in, since a link mailed to it resets the password, so
a change of it is confirmed as a password change is, and a link mailed
to the new address before it counts. sesam keeps no address and sends
no mail; it gives the pieces:

- `sesam.confirm!`, the caller confirmed, and with a block the change
  made in the confirmation's transaction;
- `sesam.user!` and `sesam.fresh!`, the caller by their own proof;
- `sesam.token` and `sesam.spend!`, a token of the application's own
  purpose, and its spend.

A confirmation runs down these steps, each refusal leaving the step
that answers it:

```text
┌──────────────────────────────────┐
│ a route of the application's:    │
│ sesam.confirm!(body, by:, kind:) │
│ body: what the page sent         │
└─────────────────┬────────────────┘
                  ▼
┌─────────────────┴────────────────┐
│ the caller: a user, by a         ├──► 403 user_required: the LAN
│ credential of their own          ├──► 403 proof_required: marked
└─────────────────┬────────────────┘
                  ▼
┌─────────────────┴────────────────┐
│ what they can confirm by: the    │
│ kinds a list names that they     │
│ can give; only where there is    │
│ none, fresh (a recent sign-in)   │
└─────────────────┬────────────────┘
                  ▼
┌─────────────────┴────────────────┐
│ of those, what is asked: by:,    ├──► 403 proof_required
│ or else the application's        │    (nothing they can give)
│ confirm_by(ctx, name, usable,    ├──► 403 confirmation_unavailable
│ kind)                            │    (nothing asked they can give)
└─────────────────┬────────────────┘
                  ▼
┌─────────────────┴────────────────┐
│ the first kind asked that the    ├──► 400 forwarded_conflict
│ body holds, counted, then        ├──► 429 too_many_tries
│ checked, before any transaction; ├──► 422 ceremony_closed (passkey)
│ none held: fresh, where asked    ├──► 403 current_password_refused,
│                                  │    passkey_refused, second_refused
│                                  ├──► 403 proof_required: not fresh
│                                  ├──► 403 confirmation_required
└─────────────────┬────────────────┘
                  ▼
┌─────────────────┴────────────────┐
│ one transaction. With a block:   ├──► 409 change_conflict
│ the account still as the caller  ├──► 403 the proof's refusal, if
│ proved it, the proof spent, the  │    spent or moved meanwhile
│ block, then changed (a kind: the ├──► 409 change_refused: rolled back
│ links withdrawn, notice queued). │
│ Without: the account still as    │
│ proved, the proof spent          │
└─────────────────┬────────────────┘
                  ▼
┌─────────────────┴────────────────┐
│ the caller's name answered;      │
│ with a block and a kind, notify  │
│ told once the change is kept     │
└──────────────────────────────────┘
```

### What can confirm a caller

`sesam.confirm!(body, by: nil, within: seconds, kind: nil)` is the
caller's name, confirmed as a password change and a passkey's are, by
any one of the proofs `by` names (`confirm_by` unless told), among
those they can give:

- `password`: theirs, where `sign_in` names it;
- `passkey`: an assertion of theirs, where a list names it, and one of
  theirs is a passkey: a security key, registered
  `discoverable: false`, is not asked;
- `totp`: their app's code;
- `code`: a code sent, from `POST /session/confirm/code`, given with
  its `sent` token;
- `fresh`: their own sign-in within `within` seconds; a key gives no
  moment.

`fresh` is only for a user who can give none of the others: where a
password, a passkey, an app or a code can be, `fresh` is nothing they
can give, whatever `by` or `confirm_by` names. A kind in `by` that no
list names, and no `fresh`, raises `Sesam::Error`.

### What the page sends

`body` is a Hash with String keys (a `TypeError` for no Hash), the
request's own (`sesam.body`), one nested in it, or a form's `params`;
the proof is read from it alone, checked and refused, under sesam's
names:

- `current` for the password;
- `totp` for an app's code;
- `code` for a code sent, and `sent`, the token it was sent with;
- `credential` for the assertion, its options from
  `POST /session/confirm/challenge`, offering the user's passkeys and
  never a security key, the authenticator verifying its user. That
  route is 404 `passkey_off` where no `passkey` is given, and 403
  `passkey_none` to a user with no passkey able to confirm: a security
  key cannot.

`GET /session` tells the page what it takes, in `confirm`:

- `["password"]` (send `current`);
- `["passkey"]` (send `credential`);
- `["totp"]` (send `totp`): for a user whose only proof is their app,
  one with no password and no passkey able to confirm;
- `["password", "passkey"]` (either);
- `["passkey", "totp"]` (either): for a user with no password, a
  passkey able to confirm and an app;
- `["fresh"]` (signed in within `fresh_for`, else sign in again): only
  for a user who can give no kind a list names; where `confirm_only`
  names `code`, it is `["code"]` for them instead;
- `[]` (nothing can).

These are the answers of the default `confirm_by`, which asks an app
only of a user with no password (the removal of the app asks the app
alone). The order depends on the configuration: it is that of the
lists as the Settings give them, `sign_in`, then `second`, then
`confirm_only`; a `confirm_by` of the application's sets its own, and
any one of the kinds named does.

### The proof checked

The first named that `body` holds is checked:

- A wrong password is 403 `current_password_refused`, counted as a
  failed sign-in, by the same keys: five wrong ones lock that name's
  password sign-in from that address, even to the right one, until
  the window passes, and a right one before that clears the count
  (never a second step's).
- A wrong mailed code is 403 `second_refused`; the last guess its
  token takes (`code_guesses`) spends it in the store.
- A wrong assertion is 403 `passkey_refused`, its ceremony spent, the
  change rolled back or not, so that its cookie cannot try again. It
  is counted by name and address (not by name alone: any session or
  key reaches a confirmation).

Each is counted by the caller's credential too, a session by its
moment and a key as one: five wrong a window for each kind of proof,
whatever addresses they come from. Someone holding the password signs in
again for another session, and so five more from another address: where
only a confirmation asks the app (`confirm_only`), their guesses at its
code grow with their addresses. Naming `totp` in `second` bounds them by
name (below). The credential then confirms no
more by that kind until the window passes (by another kind it still
may); the owner's other sessions go on.

The guesses at a sign-in's second step count here too: five wrong ones
for a name (`second_by_name`), whatever addresses they come from,
refuse its confirmations by an app, a passkey or a mailed code, 429
`too_many_tries`, from every session until the window passes. They are
guesses at the same proofs, one count. Only who holds the user's first
proof (their password, or a passkey where `second_by` asks more after
it) can make them, a second step being reached by nobody else; a
confirmation by the password goes on, but the app's removal, which
asks the app alone, waits.

None held: `fresh` where named, else 403 `confirmation_required`
([below](#the-refusals)).

### The refusals

- The LAN is refused: 403 `user_required`.
- A marked session is refused: 403 `proof_required`, and so is a
  caller nothing can confirm.
- None held and no `fresh` named: 403 `confirmation_required`, never
  counted; value `by`, the kinds space-joined; field `current` where
  the password is the one asked, `credential` where the passkey is.
- Asked for nothing the caller can give (a `fresh` withheld among
  them): 403 `confirmation_unavailable`, with no `by`.
- A wrong password: 403 `current_password_refused`
  ([The proof checked](#the-proof-checked)).
- A wrong assertion: 403 `passkey_refused`
  ([The proof checked](#the-proof-checked)).
- The user's account moved after the caller's credential was checked:
  409 `change_conflict`
  ([Two changes of one account](#two-changes-of-one-account)).

### The change's kind

`kind:` (a Symbol, the application's own: `:email_asked`) is what
`confirm_by` is told, so that a change of its own may ask a stronger
proof. With no block, that is all it does, there being no change to
tell; given with a `by:` naming proofs (not false or nil) it raises
`ArgumentError`, `confirm_by` being then not asked.

With a block, it makes the change one of sesam's kind (below): it
always also withdraws the user's recovery links and tells a notice,
so it is for a change bearing on a way in or on the account. A change
that is neither confirms by `by:`, or by the form without a block
before the application's own write. Every change of the block form,
with a kind or without, renews the user's ways generation, which
closes a second step, a ceremony or an enrolment they have pending.

One of sesam's own (`:password_set`, `:passkey_added`,
`:passkey_removed`, `:totp_added`, `:totp_removed`, `:key_added`,
`:key_removed`, `:sessions_ended`, `:session_ended`, `:link_spent`: the list is `Sesam::Web::Change::KINDS`) or one that is
no Symbol raises `ArgumentError`: the application's change never
passes as one of sesam's. A kind sesam adds later is therefore a
breaking change for an application that uses it as its own kind,
which then raises, and the release notes name it so.

### Changing in the confirmation

`sesam.confirm!(body, by:, within:, kind:) { |name, store| ... }` is
the same, the block the application's change, run in the
confirmation's transaction in `store`, which the user's change of a
way in is too. In that transaction, in order:

1. the user's ways generation renewed;
2. the proof checked and spent;
3. the block;
4. `changed`.

The name is answered. The proof is checked before the transaction
and spent in it, so a proof refused runs no block, and `changed` sees
every block, whatever its `kind` (nil where none is given).

Given a `kind` too, the block is a change of it as sesam's are:

- the user's recovery links are withdrawn with it;
- `notify(ctx, name, kind, **data)` is told once it is kept, `data`
  what the block told (`sesam.tell`).

Without a `kind`, neither. Without a block there is no change: a
`kind` reaches `confirm_by` only, and with a `by` too it raises
`ArgumentError`, as nothing would be told it. A block may remove the
user (`Users#remove`, which takes their links with them): the change
is answered and told alike. A refusal in the block keeps neither the
change nor the proof spent, nor tells anything.

The block returns: `next` ends it early, `sesam.refuse` refuses, and
an exception is raised as it is. One left by a halt, a redirect
(Sinatra's, Roda's `r.redirect`), a `return` or a `break` raises
`Sesam::Error` naming it, its transaction rolled back: a store keeps
what a transaction so left wrote, where the rest of the change (the
links withdrawn, `changed`, the notice) would not have run. The
redirect goes after the call:

```ruby
post("/me/phone") do
    number = sesam.body["number"].to_s
    sesam.confirm!(sesam.body, kind: :phone_changed) do |user, store|
        store.db[:phones].where(user:).update(number:)
    end
    redirect "/me"
end
```

What the application writes to a database other than the store's, or
sends, in that block is no part of the transaction: an error or a
refusal there does not take it back.

### Two changes of one account

Where the user's account moved after the caller's credential was
checked, 409 `change_conflict` and nothing kept:

- another change kept meanwhile;
- their sessions ended;
- the account removed and added again.

Of two changes of one user at once, one is kept, and a session never
confirms against an account it did not prove. Without a block, the
confirmation is refused alike.

A second change in the same request is guarded against what the first
left: the request holds the caller's generations as read back from
their row once the first is kept, whatever its block renewed
(`Users#password!`). A first that ended the caller's own sessions
(`end_sessions!`), or removed them, ended the credential the request
came by: the caller is then who the gate finds without it, so a
second change answers 401 `sign_in_required`, or 403 `user_required`
on the LAN.

### The caller by their own proof

`sesam.user!` is the caller's user name by a credential of their own,
a key or a session, for the application's rule of who may (an
administrator's routes). It refuses:

- the LAN, a caller known at an address by a user's name among it: 403
  `user_required`;
- a marked session (someone acting as them): 403 `proof_required`.

`sesam.fresh!(within: seconds)` is the caller's name, by their own
recent proof alone (no LAN, no marked session) given at most that long
ago (`fresh_for` unless said); 403 `proof_required` else, which the
page answers by asking them to sign in again. It refuses first as
`sesam.user!` does: on the LAN 403 `user_required`, for a marked
session 403 `proof_required`.

- A `within` that is not a whole number of seconds more than 0, or
  past the session's `lifetime`, raises `ArgumentError`, as it does
  for `sesam.confirm!`.
- A key gives no moment, so it is never fresh.
- It is for freshness alone: a change of a way in asks
  `sesam.confirm!`, which asks a password of whoever has one.

### The application's tokens

`sesam.token(purpose, name, data:, seconds: 3600)` is a token for the
application's `purpose` (a word, no dot), naming a user and carrying
`data` (any text), lasting at most a day (`Tokens::LONGEST`). One for
the caller is bound to the generations their credential was checked
with, and a confirmation held, never read again: their sessions ended
between the two leave a token that opens nothing.

`sesam.spend!(purpose, token, kind: nil) { |store, token| ... }`
spends the token once, as `Tokens::Token` (`user`, `data`,
`expires`). The block, where given, is run with it in the spend's
transaction: a refusal there undoes the spend, the token still open,
and the application's change is kept only with it. Inside a
transaction the application opened, both are kept or undone with that
one. The block returns, as `sesam.confirm!`'s does
([Changing in the confirmation](#changing-in-the-confirmation)): one
left by a halt or a redirect raises `Sesam::Error`, the token still
open, and one that rolls the store back (`store.rollback!`) is 409
`change_refused`, the token still open too, with `kind:` or without.

It is 404 `token_closed` for one used, lapsed, another purpose's, or
withdrawn by the user's sessions ended (a password reset withdraws a
change asked for before it) or by `Users#end_given!`. Failed spends
are counted by address.

`kind:` (a Symbol, the application's own, refused as
`sesam.confirm!`'s `kind:` is; the token's `purpose` is the String it
was made for) runs the spend and its block as a change of that kind
for the token's user, as `sesam.confirm!`'s block is:

- `changed` sees it;
- the user's recovery links are withdrawn with it;
- `notify(ctx, name, kind, **data)` is told once it is kept, `data`
  what the block told (`sesam.tell`).

The change's `client` is whoever spends and its `proofs` are empty,
the token being the authority: an audit row tells a change a token
confirmed by its purpose. A token closed between its read and its
spend (its user removed, or it spent meanwhile) is 404 `token_closed`
there too, as without `kind:`. Like `sesam.confirm!`, it is then never
called in a transaction the application opened.

### Confirming in a transaction, an example

`sesam.confirm!` (and `sesam.spend!` given `kind:`) changes the
store, and never in a transaction the application opened: called
inside one it raises `Sesam::Error` and keeps nothing, since what a
refused proof spends alone (a passkey's ceremony) would be undone by
its rollback. The application's work that belongs with it goes in its
block, which runs in sesam's own transaction. `sesam.spend!` without
`kind:`, `sesam.sign_in` and sesam's own sign-in, both its steps, run
inside one: a spend is kept or undone with it, a refusal is answered
inside it and undoes nothing written before, and the session cookie is
set only once it is kept.

The example below asks for an address in one route and sets it in
another:

1. `PUT /me/email`: the address asked and its revision are kept in
   the confirmation's transaction, a change of `:email_asked`, which
   withdraws the recovery links open then, the address being what
   recovery mails to. It tells the address it would replace
   (`sesam.tell(current:)`), which `notify` mails once the change is
   kept: its owner is warned of an ask while the link is still
   unspent, should someone else have made it. The token is made and
   mailed only once that is kept: a confirmation refused or rolled
   back mails and tells nothing. A user the table holds no row of (one
   invited, who never gave an address) is given one there, with no
   address to warn. The link is built from the application's base URL
   (`set :base_url`, `APP_URL` in the example's config.ru), never from
   the request, whose `Host` is the caller's to write.
2. `POST /email/confirm`: the token carries the revision; the spend's
   block sets the address only where that revision is still the
   newest asked, the update's count of rows saying so, so that an
   older link, still open, is refused (409) and stays unspent, even
   where a newer one is asked while it is spent.
3. The spend is a change of `:email_changed`, named for what it does:
   it withdraws the user's recovery links asked since, mailed to the
   address being replaced, so that they open nothing after it, and it
   tells the address replaced (`sesam.tell(previous: old)`), which
   `notify` mails once the change is kept, on the outbox.

A mail failing fails no answer over a change kept, and each notice
carries the address its own change replaced, however late the outbox
runs it.

The example prints its mails, as a deployment never does: the
server's output is a log, and a link printed there is a credential in
it. The two routes and the hook, run whole in
[examples/email-change](https://github.com/sdalu/sesam/tree/v0.15.0/examples/email-change):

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
        emails = store.db[:emails]            # the application's table
        row = emails.where(user:)
        emails.insert(user:) if row.empty?     # an invited user's first
        sesam.tell(current: row.get(:address))       # for the notice
        row.update(pending: revision, pending_address: address)
    end
    token = sesam.token("email", name, data: revision)  # once kept
    mail(address, "#{settings.base_url}/email##{token}")  # config.ru's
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

### Checking an address

An address is checked before anything is asked: one that is no mail
address, or holds a control character (a CR and LF would write a
header of the mail it is sent in), is 422 `change_refused` (`field`:
`email`).

sesam counts wrong passwords given to `sesam.confirm!`; asking for a
change is the application's to throttle, since each ask mails a link
to an address the asker names: here three a window by caller
(`sesam.settings.throttle`), 429 `too_many_tries` past them.

Of the `Users` calls an application makes behind its own routes, those
that give a way in want `sesam.confirm!` before them when a user asks
for themselves: a key minted for oneself (`Users#key`), as a new mail
address does. Ending one's sessions (`Users#end_sessions!`) wants it
too, as `DELETE /sessions` does: a stolen cookie alone must not sign
its owner out of every browser.

An application's own route confirmed by `sesam.confirm!` with a
`kind:` of its own is told and closes the recovery links as sesam's
are; it still takes a key, which `DELETE /sessions` refuses (refuse it
with `sesam.caller.how == "key"`).
