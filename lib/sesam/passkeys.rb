# frozen_string_literal: true

module Sesam
    # The passkeys each user registered (WebAuthn), in the store: the
    # public half of each device's key pair, by its credential id. What is
    # kept signs nothing; the private half never leaves the authenticator.
    #
    # `sign_count` is the authenticator's own counter, the last one
    # seen (#seen!): the webauthn gem refuses an assertion whose counter
    # does not grow past it (SignCountVerificationError, so
    # Passkey#authenticate! answers nil), since one repeated or going
    # back means two authenticators answer for one credential; unless
    # both are zero, as a synced passkey's stay. `label` is the
    # person's own name for the device, the one thing in a record they
    # can act on ("which of these is the phone I lost").
    #
    # A passkey added, cleared or removed is a change of its user's way
    # in (Users#ways_changed!), in the write's transaction, which locks
    # the user's row before it writes theirs (Users#held!).
    class Passkeys
        # A passkey for no user, or a credential id registered already.
        class Error < Sesam::Error; end

        # A credential id registered already, whoever holds it.
        class Taken < Error; end

        TABLE = :passkeys

        # discoverable: whether the authenticator stores it, signing in
        # without a name (a passkey), or must be offered its id (a
        # security key). used_at: when an assertion of its was last
        # accepted (#seen!), nil for none since it was registered.
        Registered = Data.define(:id, :user, :public_key, :sign_count,
                                 :label, :created_at, :discoverable, :used_at)

        # guarded: whether these write inside a Web::Change (Users#new).
        def initialize(store, guarded: false)
            @store = Sesam.store!(store)
            @guarded = guarded
        end

        # `name` as Users keeps it, whatever its case; Users::Error
        # user_unknown for no such user (Users#found!), as for each call
        # here given a name.
        def found!(name) = users.found!(name)

        # A user's passkeys, oldest first.
        def of(name)
            @store.all(TABLE, order: %i[created_at id], user: found!(name))
                  .map { entry(it) }
        end

        def find(name, id)
            user = found!(name)
            row = text?(id) && @store.first(TABLE, user:, id: id.to_s)
            entry(row) if row
        end

        # Whose credential `id` is, or nil.
        def owner_of(id)
            @store.first(TABLE, id: id.to_s)&.[](:user) if text?(id)
        end

        # A new credential `id` for `name`; Taken for one registered
        # already, whoever holds it (WebAuthn: a credential id is
        # refused when already registered), its record left as it is:
        # replacing it would give its id another public key and a
        # counter from zero. kept: what the record holds besides
        # (Registered: public_key, sign_count, label, discoverable,
        # true unless said). Claimed through the store's key on the id,
        # so that of two registering one id, one wins.
        def add(name, id:, **kept)
            @store.transaction do
                record = row(user!(name), id, kept)
                unless @store.claim(TABLE, record)
                    raise Taken, "credential #{id} is registered already"
                end
                users.ways_changed!(record[:user])
            end
        end

        # Every passkey of `name` gone (a lost device, a reset); how many.
        def clear(name) = changed(name) { @store.delete(TABLE, user: it) }

        # The passkeys `name` keeps afterwards.
        def remove(name, id)
            changed(name) do |user|
                text?(id) ? @store.delete(TABLE, user:, id: id.to_s) : 0
            end
            of(name)
        end

        # After an assertion verified against `found` (its Registered as
        # read): whether its counter is now `sign_count`, and it was used
        # `now`, written where
        # the record still holds the public key and the counter it was
        # verified against. false where the counter moved meanwhile
        # (another assertion verified against the same counter won), or
        # the key is gone or another. Never creates one.
        def seen!(found, sign_count, now: Time.now)
            @store.update(TABLE, { sign_count: sign_count.to_i,
                                   used_at: Stamp.ms(now) },
                          user: found.user, id: found.id,
                          public_key: found.public_key,
                          sign_count: found.sign_count) == 1
        end

        # Whether `name` is let in (Users#lock!): whose passkey verifies
        # proves no one while they are locked, or once they are gone.
        def admitted?(name) = !users.admitted_gens(name).nil?

        private

        def users = Users.new(@store, guarded: @guarded)

        # Whether `id` could be a credential's: an answer's is whatever
        # its sender wrote, and SQL takes no NUL.
        def text?(id)
            text = id.to_s
            text.valid_encoding? && !text.include?("\0")
        end

        # How many of `name`'s passkeys the block (given the name)
        # deleted, in one transaction with the change of their way in
        # where any.
        def changed(name)
            @store.transaction do
                name = users.held!(name)
                yield(name).tap do |gone|
                    users.ways_changed!(name) if gone.positive?
                end
            end
        end

        # `name` as Users keeps it, whatever its case, its row locked
        # (Users#row_held), so that the passkey is the user's and not
        # a second spelling's;
        # Error for a name no user has, whose passkey a user added later
        # under it would inherit (a store need not hold a foreign key).
        def user!(name)
            users.row_held(name)&.[](:name) or
                raise Error, "no user #{name}"
        end

        # The row of `name`'s passkey `id`, registered now, its label as
        # text (a Symbol names a column in SQL).
        def row(name, id, kept)
            { id:, user: name, public_key: kept.fetch(:public_key),
              sign_count: kept.fetch(:sign_count).to_i,
              label: kept.fetch(:label)&.to_s, created_at: Stamp.ms(Time.now),
              discoverable: kept.fetch(:discoverable, true) ? true : false,
              used_at: nil }
        end

        def entry(row)
            kept = Stamp.times(row.slice(*Registered.members), :created_at,
                               :used_at)
            Registered.new(**kept, discoverable: kept[:discoverable] != false)
        end
    end
end
