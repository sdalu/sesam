# sesam

How it works: README.md. Why it is shaped so: DESIGN.md. What closes
a round: CHECKLIST.md.

Gate: `bundle exec rake`

Ruby style: the `ruby` skill (4-space indentation, double quotes,
`.rubocop.yml` is its rule set).

## Traps

- Releases are the owner's: never create or push a tag, nor move
  `VERSION`, unasked.
- The pinned values in test/password_test.rb and test/session_test.rb
  are a deployed user's stored password hashes and live session
  cookies, which must keep checking: never regenerated to make a test
  pass.
- Inside `module Sesam`, `Sinatra` is `Sesam::Sinatra`: Sinatra's own
  is `::Sinatra`. Sequel is written `::Sequel` there too, so that a
  `Sesam::Sequel` would never capture it; none is defined.
- Inside `Sesam::Sinatra`, `Tokens` is `Sesam::Sinatra::Tokens` (the
  routes and helpers): the core class is written `Sesam::Tokens` there.
- Sequel is optional: `require "sesam"` must not load it (test/
  sequel_test.rb); SequelStore and `Sesam.migrate` come with
  `require "sesam/sequel"`.
- base64 is no longer a default gem in Ruby 3.4: it is a dependency
  in the gemspec, or `require "base64"` fails under bundler.
