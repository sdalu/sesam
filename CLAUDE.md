# sesam

How it works: README.md and docs/. Why it is shaped so: DESIGN.md.
What closes a round: CHECKLIST.md.

Gate: `bundle exec rake`

Ruby style: the `ruby` skill (4-space indentation, double quotes,
`.rubocop.yml` is its rule set).

## Traps

- Releases are the owner's: never create or push a tag, nor move
  `VERSION`, unasked.
- The pinned values in test/password_test.rb are a deployed user's
  stored password hashes, which must keep checking: never regenerated
  to make a test pass.
- Inside `Sesam::Proofs`, `Passkey` and `Totp` are the proof kinds
  (Proofs::Passkey, Proofs::Totp): sesam's own classes are written
  `Sesam::Passkey` and `Sesam::Totp` there.
- Inside `module Sesam`, Sequel is written `::Sequel`, so that a
  `Sesam::Sequel` would never capture it; none is defined.
- `require "sesam"` loads nothing under `Sesam::Web` (test/
  outbox_test.rb): the Outbox Settings makes is the core's
  (`Sesam::Outbox`), and what a test asks of the web layer needs
  `require "sesam/web"`, which loads no Sinatra: its front needs
  `require "sesam/web/sinatra_extension"`. A test reading what a hook
  was told off the request (notify, the recovery hooks) drains the
  outbox first (WebSupport#call).
- Sequel is optional: `require "sesam"` must not load it (test/
  sequel_test.rb); SequelStore and `Sesam.migrate` come with
  `require "sesam/sequel"`.
- An invitation whose reset keeps the user's app (Settings#drops?:
  a recovery link always, `recovery:` having no `totp` field; an
  administrator's where `invitation:` says `totp: :keep`) is spent
  only with a code of it (InviteSecond), and removing the app asks
  its code, not the password: a test where the user holds an app
  gives `totp:` (test/totp_held.rb has the secret and a code).
- test/examples_test.rb parses an example's config.ru again for each
  test and loads its app.rb once: a config.ru defines no constant or
  method (a second parse would warn; hooks are a class in app.rb), and
  gives its front its Settings each time, on Sinatra
  `run Sesam::Web::SinatraExtension.bind(App, settings:)` (the class
  checked anew), on Rack `use(Sesam::Web::RackMiddleware, settings:)`,
  on Roda `app.plugin(Sesam::Web::RodaPlugin, settings:)` on a
  `Class.new` of its own. A test that changes the Sinatra class
  (`set :environment`) puts it back.
- base64 is no longer a default gem in Ruby 3.4: it is a dependency
  in the gemspec, or `require "base64"` fails under bundler.
