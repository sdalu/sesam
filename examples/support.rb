# frozen_string_literal: true

require "fileutils"
require "tmpdir"

require "sesam"

# What every example sets up alike, none of it the point of one: the
# store it keeps its users in, and its secrets. A real deployment
# gives its own store (its database, or a JSON file kept across
# restarts) and its secrets from its environment.
module SesamExample
    # SESAM_STORE=json: a JsonStore in a directory of its own, removed
    # at exit; else a Sequel SQLite in memory (the sequel and sqlite3
    # gems), migrated. Either is empty at each boot.
    def self.store = ENV["SESAM_STORE"] == "json" ? json : sequel

    def self.sequel
        require "sesam/sequel"
        db = Sequel.sqlite
        Sesam.migrate(db)
        Sesam::SequelStore.new(db)
    end

    def self.json
        dir = Dir.mktmpdir("sesam-example")
        at_exit { FileUtils.remove_entry(dir) }
        Sesam::JsonStore.new(File.join(dir, "users.json"))
    end

    # ENV[name], else a fallback anyone reading this file knows.
    def self.secret(name)
        given(name, "example only, never a secret: #{name}".ljust(40, "."))
    end

    # ENV[name], else the host every example is reached at here: the
    # base URL a link mailed to a user is built from, never the
    # request's, whose Host is the caller's to write.
    def self.url(name) = given(name, "https://app.example.org")

    # ENV[name], else `fallback`, which serves an example alone:
    # refused where RACK_ENV is production, so that a deployment cannot
    # start on it.
    def self.given(name, fallback)
        ENV.fetch(name) do
            if ENV["RACK_ENV"] == "production"
                raise "#{name} is not set: an example's fallback is " \
                      "not for production"
            end
            fallback
        end
    end
end
