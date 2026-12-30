# To do

Candidates, not commitments: each entry says what is missing, what it
would take and what it costs. An entry leaves when its work lands, or
for DESIGN.md, with its reason, when it is turned down.

## A user the proxy signed in (REMOTE_USER)

A proxy with a sign-in of its own (Apache's Basic auth, over every
application of a host) asks once for all of them, and sesam then asks
again. An application could take the proxy's word for who is calling.

`REMOTE_USER` is the proxy's own variable, and is not in the request it
forwards: the proxy copies the name into a header, which sesam reads
where a setting, off by default, names it.

What it must hold to:

- The header is read only where the peer itself (`REMOTE_ADDR`) is one
  of `proxies`; from anyone else it is ignored.
- The proxy the client reaches sets it or removes it on every request.
  A header's `-` and `_` are one to Rack, so that `X_Remote_User` passes
  for `X-Remote-User`: a name with neither, or both removed.
- The name is a user of the store, not locked. An unknown one is
  refused, not made.
- It is a way in of its own in `sesam.caller`, neither a session nor a
  LAN address, and confirms no change (`sesam.confirm!`,
  `sesam.fresh!`): the browser sends the proxy's password by itself.
- A write is checked for its origin all the same, for that same reason.

What it costs, for the guide to say:

- Signing out does nothing: the browser goes on sending the password.
- No failure is counted and no second proof is asked: both are the
  proxy's.
- Users are kept twice, under one name.
- With `127.0.0.1` in `proxies`, any program of the host that reaches
  the application is any user, no longer a LAN caller alone.

A password asked of a directory (the hook `check_password`) is not this:
it is given a name and a password, where the proxy gives a name alone, on
every request. Both have the passwords kept elsewhere, so that no route
sets one: `Settings#passwords_asked?` would say it for this too.

To settle first: whether a session or a key sent beside the header wins
over it, and what an address in `lan` is then.

For a single application, dropping the proxy's sign-in in front of it
needs nothing of sesam, and keeps sign-out, the limits and passkeys.
