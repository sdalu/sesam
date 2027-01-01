# frozen_string_literal: true

require "securerandom"

require "sesam/version"
require "sesam/message"
require "sesam/password"
require "sesam/stamp"
require "sesam/signed"
require "sesam/tokens"
require "sesam/session"
require "sesam/forwarded"
require "sesam/throttle"
require "sesam/shared_throttle"
require "sesam/spent"

# Who may use a small Rack application, and how they prove it
# (README.md): passwords kept as scrypt hashes, sessions as signed
# cookies, the caller behind trusted proxies read from Forwarded, and
# failures counted over a window; users, their keys, invitations,
# LAN addresses and passkeys kept in a store, the application's
# database wrapped or a file of its own.
module Sesam
    # What sesam refuses, whatever the piece.
    class Error < StandardError; end

    # A database or a document newer than this sesam: sesam is
    # updated, the data never read as if older.
    class TooNew < Error; end

    # A row whose key (Store::KEYS) another row holds: of two writers,
    # the one raising wrote nothing.
    class Conflict < Error; end

    # What every store answers to.
    STORE = %i[all first locked count insert claim update delete
               delete_before transaction rollback! in_transaction?
               after_commit after_rollback].freeze

    # Whether `given` answers every call of a store (STORE).
    def self.store?(given) = STORE.all? { given.respond_to?(it) }

    # What a failure is logged as: its class and a random id to find it
    # by, never its message, which may hold an address or a link.
    def self.failure(error) = "#{error.class} (id #{SecureRandom.hex(8)})"

    # `given` as a store; Error for anything else, naming the calls of
    # a store it lacks (STORE), which a store of the application's own
    # written for an older sesam is to add; a Sequel database given
    # bare told how it is wrapped instead: wrapped, it is a store, never
    # silently.
    def self.store!(given)
        return given if store?(given)
        if defined?(::Sequel::Database) && given.is_a?(::Sequel::Database)
            raise Error, "not a store: a Sequel database is given as " \
                         "Sesam::SequelStore.new(db), from sesam/sequel"
        end
        raise Error, lacking(given)
    end

    # What `given` lacks of a store, said: "not a store: it lacks ..."
    # naming the calls of STORE it does not answer.
    def self.lacking(given)
        lacks = STORE.reject { given.respond_to?(it) }
        "not a store: it lacks #{lacks.join(", ")} (Sesam::STORE)"
    end
end

require "sesam/label"
require "sesam/store"
require "sesam/json_store"
require "sesam/users"
require "sesam/passkeys"
require "sesam/totp"
require "sesam/totps"
require "sesam/networks"
require "sesam/credential"
require "sesam/access"
require "sesam/proofs"
require "sesam/settings"
