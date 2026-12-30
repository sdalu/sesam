# frozen_string_literal: true

source "https://rubygems.org"

gemspec

group :development, :test do
    gem "minitest", "~> 6.1"
    # Mock and stub, extracted from minitest at 6.
    gem "minitest-mock", "~> 5.27"
    gem "rake", "~> 13.4"
    gem "rubocop", "~> 1.93"
    # sesam/sequel's store, on a database the tests keep in memory.
    gem "sequel", "~> 5.111"
    gem "sqlite3", "~> 2.12"
    # sesam/passkey's relying party, and its fake authenticator.
    gem "webauthn", "~> 3.5"
    # sesam/web's routes, driven as a browser would.
    gem "rack-test", "~> 2.3"
    gem "sinatra", "~> 4.2"
    # The Rack and Roda examples' host check (Rack::Protection::
    # HostAuthorization), which neither framework has of its own.
    gem "rack-protection", "~> 4.2"
    # sesam/web's Roda front (Sesam::Web::RodaPlugin) and its example.
    gem "roda", "~> 3.111"
    # The LDAP directory of docs/hooks.md's example (Passwords kept
    # elsewhere); an application adds it itself, sesam needs none.
    gem "net-ldap", "~> 0.22"
end

group :development do
    # The examples' run command (bundle exec rackup examples/NAME/config.ru),
    # and a server for it.
    gem "puma", "~> 8.2"
    gem "rackup", "~> 2.3"
    # The resolved bundle checked against the Ruby advisory database.
    gem "bundler-audit", "~> 0.9"
end
