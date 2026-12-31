# Passkeys

Back to the [README](../README.md).

```ruby
require "sesam/passkey"   # needs the webauthn gem

passkey = Sesam::Passkey.new("https://app.example.org", name: "App",
                             handle: ENV.fetch("PASSKEY_HANDLE"))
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

[examples/passkeys](https://github.com/sdalu/sesam/tree/v0.13.0/examples/passkeys)
runs sesam's routes for both: a passkey signing in without a name, and a
security key asked after a password.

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

### The origin and the names

The origin is what the browser's address bar shows: `https://HOST`
with an optional port, or `http://localhost`, written as the browser
writes it: scheme and host in lower case, no default port (`:443`,
`:80`). Anything else is refused (`Sesam::Passkey::Error`, its message
saying what to write), since an origin written otherwise would refuse
every ceremony:

- the host is a DNS name, an underscore allowed: WebAuthn takes no IP
  address, `127.0.0.1` included (`http://localhost` serves on one's
  own machine), and no wildcard;
- a name that is not ASCII is written in punycode, as the browser
  sends it (`https://xn--mnchen-3ya.example`);
- a port is from 1 to 65535, in plain decimal;
- a user, a path, a query or a fragment is no part of an origin.

The names given beside it:

- `name` is what the browser shows when it asks for a finger;
- `handle` is what each user's handle, which their devices keep and
  may show, is derived from: it is the SHA-256 of `handle` and their
  name. WebAuthn wants a user handle that tells nothing of the user,
  and one made with a `handle` anyone can guess (the application's
  name) tells it to whoever tries names. A new application gives a
  random value of its own (`openssl rand -hex 32`) and keeps it as
  long as its passkeys, beside its secrets.

An application with passkeys registered leaves `handle` as it is.
Changed, every device registers again, and only once its old passkey
is removed:

- the old one no longer signs in nor confirms (403
  `passkey_refused`), though `GET /session` still offers `passkey` to
  confirm;
- it is still excluded where its device registers, so the device
  refuses, until it is removed: by its user (`DELETE /passkeys/:id`,
  confirmed by their password), by an invitation whose policy drops
  the passkeys, or by `Passkeys#clear`.

### The challenge between the calls

The challenge between the two calls of a ceremony is the caller's to
carry: sesam's routes carry it as a `ceremony.KIND` token (Tokens) in
a cookie (Session#ceremony_for), one for each kind
(Session#ceremony_name).

### A device registered already

The options `registration_for` gives name the user's passkeys, so that
a device holding one refuses to register twice. A security key's
(`discoverable: false`) name their security keys too; a passkey's do
not, so that a security key can become a passkey. `excluding: false`
names none, for a registration that drops them: the device to register
again is then one of theirs.

### What is refused, and what is raised

- `authenticate!` answers nil for a signature, challenge, origin or
  credential that is not right, and for a user handle returned that is
  not the credential's owner's;
- `register!` raises `WebAuthn::Error`, for a passkey whose
  authenticator did not verify its user too (the options
  `registration_for` gives require it; a security key,
  `discoverable: false`, is registered without), and for one whose
  `id` or `rawId` is not exactly the credential id its authenticator
  attested, in base64url without padding, as a browser writes it;
- what the store raises (`Passkeys#add`, `#seen!`, the lookup), and
  what sesam's own code raises while the gem verifies, propagate from
  both as they were rather than as a refused passkey: only what the
  gem and its decoders raise on the answer is a refusal;
- `authenticate!` refuses a security key's assertion whatever
  `stored` is (a second factor, no proof of the person);
  `stored: true`, as `POST /session` passes it, also wants a user
  handle returned.

### The person, or a device

`authentication` and `authenticate!` prove the person: the options
require their authenticator to verify them (a PIN, a finger), and the
check refuses an assertion it did not, with nothing to say otherwise.
A second step after a first proof wants possession of a device alone,
which is its own pair of calls: `possession(allow: ids)` for the
options (user verification not asked, so a security key without a PIN
answers) and `possessed!(credential, challenge, keys)` for the check.

### Labels

A label is text, cut at 60 graphemes and 255 code points (one grapheme
may be many), never inside a grapheme; control characters and bytes
that are no text are taken out, spaces and invisible marks at either
end dropped, before the cut and after it. None given, or nothing left,
is none (nil), for the page to name in its own language.

An API key's is the same where its user makes it (`POST /keys`).
`Users#key`'s `label:` has the same characters taken out, and is neither
cut nor trimmed: it is an administrator's to write.

