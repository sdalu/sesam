# frozen_string_literal: true

require "fileutils"
require "tmpdir"

require "sesam"

# What every example sets up alike, none of it the point of one: the
# store it keeps its users in, its secrets and its proxies, each from
# the environment, and a fallback only where SESAM_EXAMPLE=1 asks for
# one.
module SesamExample
    # The store the application keeps: a Sequel database at
    # SESAM_DATABASE_URL (the sequel gem and its adapter's), migrated,
    # else a JsonStore at SESAM_STORE_PATH. Neither given, a store
    # empty at each boot, under SESAM_EXAMPLE=1 alone: a JsonStore in a
    # directory of its own removed at exit where SESAM_STORE=json, else
    # a Sequel SQLite in memory (the sqlite3 gem).
    def self.store
        return sequel if ENV.key?("SESAM_DATABASE_URL")

        path = ENV.fetch("SESAM_STORE_PATH", nil)
        return Sesam::JsonStore.new(path) if path

        unkept!("SESAM_DATABASE_URL or SESAM_STORE_PATH")
        ENV["SESAM_STORE"] == "json" ? scratch : sequel
    end

    # A Sequel store, for an example keeping tables of its own beside
    # sesam's: at SESAM_DATABASE_URL, else in memory under
    # SESAM_EXAMPLE=1 alone.
    def self.sequel
        require "sesam/sequel"
        Sesam::SequelStore.new(database.tap { Sesam.migrate(it) })
    end

    # The connections `store`'s database holds closed, where it is one
    # kept (one in memory would go with its own), as the boot ends: a
    # server forking its workers after it (puma's, from two on) would
    # hand each the same connection, closed on SQLite, shared
    # elsewhere. Each process opens its own at its first call.
    def self.let_go(store)
        return if store.is_a?(Sesam::JsonStore)

        store.db.disconnect unless in_memory?(store.db)
    end

    # Whether `db` is an SQLite one in memory: no name, or :memory:
    # (sqlite:/, sqlite::memory:). It serves one process: a server that
    # forks its workers wants a file (sqlite://PATH), a child finding
    # the one in memory closed.
    def self.in_memory?(db)
        db.database_type == :sqlite &&
            ["", ":memory:"].include?(db.opts[:database].to_s)
    end

    # alice added to `store` with ALICE_PASSWORD where it holds none,
    # and what the block, given its Users, writes for her: the whole in
    # one transaction, so that a boot failing at any of it keeps no
    # alice without a password, whom the next would find there and pass
    # over. The block's value, once kept; nil where she is there
    # already, added meanwhile by another process's boot among them (a
    # server's workers starting at once on a new store), found under
    # the transaction, or by its insert on a database whose
    # transactions do not wait for each other.
    def self.alice(store)
        users = Sesam::Users.new(store)
        return if users.named("alice")

        password = secret("ALICE_PASSWORD")
        store.transaction do
            next if users.named("alice")

            users.password!(users.add("alice"), password)
            yield users if block_given?
        end
    rescue Sesam::Users::Error => e
        raise unless e.said.code == :user_exists
    end

    def self.database
        url = ENV.fetch("SESAM_DATABASE_URL", nil)
        return Sequel.connect(url) if url

        unkept!("SESAM_DATABASE_URL")
        Sequel.sqlite
    end

    # The directory is removed by the process that made it alone: a
    # server's worker, forked from it, runs its at_exit too.
    def self.scratch
        dir = Dir.mktmpdir("sesam-example")
        maker = Process.pid
        at_exit { FileUtils.remove_entry(dir) if Process.pid == maker }
        Sesam::JsonStore.new(File.join(dir, "users.json"))
    end

    # A store forgetting every password and key at each boot serves an
    # example alone: refused unless SESAM_EXAMPLE=1, naming `names`.
    def self.unkept!(names)
        return if example?

        raise "#{names} is not set: give the store to keep, or " \
              "SESAM_EXAMPLE=1 to run an example on one emptied at each boot"
    end

    # ENV[name], else a fallback anyone reading this file knows.
    def self.secret(name)
        given(name, "example only, never a secret: #{name}".ljust(40, "."))
    end

    # ENV[name], else the host every example is reached at here: the
    # base URL a link mailed to a user is built from, never the
    # request's, whose Host is the caller's to write.
    def self.url(name) = given(name, "https://app.example.org")

    # ENV["PROXIES"], the addresses or networks of the proxies clients
    # come through, apart by spaces or commas: empty, they connect
    # directly, as the fallback has it. A deployment says it, a proxy
    # left out counting every client behind it as one.
    def self.proxies = given("PROXIES", "").scan(/[^\s,]+/)

    # ENV[name], else `fallback`, which serves an example alone: only
    # where SESAM_EXAMPLE=1 asks for it, refused otherwise whatever
    # RACK_ENV or APP_ENV says, so that a copy deployed under any name
    # cannot start on a value anyone reading this file knows.
    def self.given(name, fallback)
        ENV.fetch(name) do
            next fallback if example?

            raise "#{name} is not set: set it, or SESAM_EXAMPLE=1 to run " \
                  "an example on its fallback"
        end
    end

    def self.example? = ENV["SESAM_EXAMPLE"] == "1"
end
