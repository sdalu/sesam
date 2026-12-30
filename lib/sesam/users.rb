# frozen_string_literal: true

require "openssl"
require "securerandom"

require "sesam/identity"
require "sesam/message"
require "sesam/password"
require "sesam/store"
require "sesam/users/passwords"
require "sesam/users/invitations"
require "sesam/users/account"
require "sesam/users/keys"
require "sesam/users/listing"
require "sesam/users/locking"

module Sesam
    # Who may use the application, kept in a store (Sesam.store!, the
    # tables of Sesam.migrate): a user is a name, their login, who signs
    # in with a password or a passkey set through an invitation (a
    # single-use link, Users#invite), or sends an API key (Users#key).
    # Neither a key nor an invitation is kept: only its SHA-256 digest,
    # enough to recognise it (both are 256 random bits, so a fast digest
    # loses nothing) and useless to present.
    #
    # What the application knows of a person besides (names to greet
    # them by, an address to mail) is the application's, in a table of
    # its own keyed by the user; names it keeps for itself (an audit's
    # `root`) are refused (`reserved`).
    class Users
        # What a user cannot be given, said to a person (Message): an
        # administrator naming a user, an address, a key, or the person
        # choosing a password. Its message is the English.
        class Error < Sesam::Error
            attr_reader :said

            def initialize(code, **values)
                @said = Message.new(code:, values:)
                super(@said.to_s)
            end
        end

        # A user's name: ASCII letters and digits, then _ . - too, 48 at
        # most (a UUID with its dashes), always fewer than the 64 of a
        # digest a sign-in is counted by (Web::ThrottleKeys#try_key). The
        # ranges are explicit and the match minds case, since one that
        # does not would take a character whose case folds to an ASCII
        # letter (U+212A KELVIN SIGN, U+017F LONG S) for that letter.
        NAME = /\A[A-Za-z0-9][A-Za-z0-9_.-]{0,47}\z/

        # The key a name is found by: in lower case; nil for a name
        # NAME refuses, which is no user's (#downcase would fold U+212A
        # to k, and a store comparing with padding would take "alice "
        # for alice), so that a lookup and the throttle, which counts
        # no such name as a user's (Web::ThrottleKeys#try_key), agree.
        def self.name_key(name)
            text = name.to_s
            text.downcase if text.ascii_only? && NAME.match?(text)
        end

        # Refuses a store holding a name among `names` (a store's users)
        # that #add would refuse now, ASCII and NAME: a name sesam once
        # let in (NAME minding no case took U+212A for k) is found by
        # no key, and must be renamed before a migration goes on. A
        # Sesam::Error naming each as `inspect` shows it, and saying how
        # to rename, which sesam does not (docs/users.md, Renaming a
        # user).
        def self.misnamed!(names)
            bad = names.map(&:to_s)
                       .reject { it.ascii_only? && NAME.match?(it) }
            return if bad.empty?
            raise Sesam::Error, "users whose names are no user's name: " \
                                "#{bad.sort.map(&:inspect).join(", ")}; " \
                                "rename each by hand, then migrate again: " \
                                "#{RENAMING}"
        end

        # Refuses a store holding two names among `names` that differ by
        # case alone, which would share a key (.name_key): nothing here
        # can choose between them.
        def self.doubled!(names)
            twice = names.map(&:to_s).group_by(&:downcase)
                         .values.select { it.size > 1 }.flatten
            return if twice.empty?
            raise Sesam::Error, "users whose names differ by case alone: " \
                                "#{twice.sort.join(", ")}; rename one"
        end

        Key = Data.define(:id, :user, :label, :created_at)

        # A user's generations (#gens), each random (Store.random_id):
        # what a session or a token was given under counts while the
        # generation is the same. `sessions` ends with their sessions
        # (#end_sessions!), `given` with what was given on their behalf
        # (#end_given!), `ways` with a change of a way in.
        Gens = Data.define(:sessions, :given, :ways)
        include Invitations
        include Passwords
        include Account
        include Keys
        include Listing
        include Locking

        # What is a user's, gone with them (#remove).
        OWNED = (Store::TABLES - %i[users spent]).freeze

        # What is bound to its user's name, and no use under another: a
        # passkey answers with the handle of the name it was registered
        # under, an app's secret is sealed under the name (Totp#seal).
        BOUND = %i[passkeys totps].freeze

        # How a user is renamed by hand (#misnamed!), sesam having no
        # rename (docs/users.md, Renaming a user).
        RENAMING = "users.name and users.name_key (its lower case), and " \
                   "the user column of #{(OWNED - BOUND).join(", ")} and " \
                   "of the application's own tables; their rows of " \
                   "#{BOUND.join(", ")} are deleted, bound to the old " \
                   "name: they register and enrol again".freeze
        private_constant :BOUND, :RENAMING

        Row = Data.define(:name, :password, :created_at, :keys, :passkeys,
                          :invite, :addresses, :locked)

        # reserved: names no user may take, whatever their case;
        # strings or symbols. guarded: whether these Users write inside
        # a Web::Change, whose guard renews the ways (#ways_changed!).
        def initialize(store, reserved: [], guarded: false)
            @store = Sesam.store!(store)
            @reserved = reserved.map { it.to_s.downcase }.freeze
            @guarded = guarded
        end

        # `name` as a user's name; Error for one malformed or reserved.
        def self.name!(name, reserved: [])
            text = name.to_s
            unless text.ascii_only? && NAME.match?(text)
                raise Error.new(:user_name_malformed, name: text)
            end
            if reserved.include?(text.downcase)
                raise Error.new(:user_name_reserved, name: text)
            end
            text
        end

        def exists?(name) = !named(name).nil?

        # The name `name` is kept as, whatever its case, or nil: a name
        # is one person's whatever case it is typed in (#add refuses two
        # that differ by case alone), found by the key of the name in
        # lower case. Read from the row, never `name` itself.
        def named(name) = row_named(name)&.[](:name)

        # #named, the users read once whatever `name` is: where the time
        # of an answer must not say whether it could be a user's.
        def name_sought(name) = row_sought(name)&.[](:name)

        # The key no user has (#name_key gives none so): what is read for
        # a name that is no user's (#row_sought).
        NO_KEY = "?"
        private_constant :NO_KEY

        def row_sought(name)
            @store.first(:users, name_key: Users.name_key(name) || NO_KEY)
        end

        # The user's row for `name`, whatever its case (#named), or nil.
        def row_named(name)
            key = Users.name_key(name) or return nil
            @store.first(:users, name_key: key)
        end

        # `name` as the String it is kept as, its case too; Error
        # user_unknown for no such user: what each call given a user's
        # name resolves it with (Passkeys and Totps too), so that it
        # acts on the user whatever the case typed, and a name no user
        # has is never answered as one holding nothing. A Symbol
        # written as it is would match nothing in a file, and name a
        # column in SQL.
        def found!(name) = row_found!(name)[:name]

        # The user's row for `name` (#row_named); Error as #found!.
        def row_found!(name)
            row_named(name) or raise Error.new(:user_unknown, name: name.to_s)
        end

        def names = @store.all(:users, order: [:name]).map { it[:name] }

        def any? = @store.count(:users).positive?

        # A name is refused when it differs from a user's by case alone:
        # two such would be told apart by nobody reading an audit, and a
        # database comparing without case would take one for the other.
        # Refused by the store's key on name_key (a Conflict), not by a
        # read before the insert, which two adding at once both pass.
        def add(name, now: Time.now)
            name = Users.name!(name, reserved: @reserved)
            @store.insert(:users, fresh(name, now))
            name
        rescue Conflict
            raise Error.new(:user_exists, name: taken(name))
        end

        # The user gone, and with them their keys, invitations, passkeys
        # and sessions (whoever reads a session asks whether its name
        # exists). Taken here, in one transaction: a store need not
        # cascade. The user's row locked first, as wherever theirs is
        # written with it: a spend holding it is waited for, never met
        # half way.
        def remove(name)
            @store.transaction do
                name = held!(name)
                OWNED.each { @store.delete(it, user: name) }
                @store.delete(:users, name:)
            end
        end

        # #found!, the user's row locked (Store#locked) for a write of
        # the transaction that depends on what was read, or that writes
        # what is theirs (Passkeys and Totps too): the user's row first,
        # one order for all.
        def held!(name)
            row_held(name)&.[](:name) or
                raise Error.new(:user_unknown, name: name.to_s)
        end

        # #row_named, the row locked.
        def row_held(name)
            key = Users.name_key(name) or return nil
            @store.locked(:users, name_key: key)
        end

        private

        # The row of `name`, added `now`: the key of its name, and a
        # generation of each kind of its own (Store.random_id).
        def fresh(name, now)
            { name:, name_key: Users.name_key(name),
              created_at: Stamp.ms(now),
              sessions_gen: Store.random_id, given_gen: Store.random_id,
              ways_gen: Store.random_id, locked_at: nil }
        end

        # The spelling kept of the name `name` met, `name` itself inside
        # a transaction, which the refused insert may have left aborted
        # (PostgreSQL): no read there.
        def taken(name)
            (@store.in_transaction? ? nil : named(name)) || name
        end

        def digest(secret) = OpenSSL::Digest.hexdigest("SHA256", secret.to_s)

        # `column` of the first row `equal` matches, nil for none.
        def get(table, column, **equal)
            @store.first(table, **equal)&.[](column)
        end
    end
end
