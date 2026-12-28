# The parts

Back to the [README](../README.md).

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
