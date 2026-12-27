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
    class Passkeys
        # A credential id another user holds.
        class Error < Sesam::Error; end

        TABLE = :passkeys

        # discoverable: whether the authenticator stores it, signing in
        # without a name (a passkey), or must be offered its id (a
        # security key).
        Registered = Data.define(:id, :user, :public_key, :sign_count,
                                 :label, :created_at, :discoverable)

        def initialize(store)
            @store = Sesam.store!(store)
        end

        # A user's passkeys, oldest first.
        def of(name)
            @store.all(TABLE, order: %i[created_at id], user: name.to_s)
                  .map { entry(it) }
        end

        def find(name, id)
            row = @store.first(TABLE, user: name.to_s, id: id.to_s)
            row && entry(row)
        end

        # Whose credential `id` is, or nil.
        def owner_of(id) = @store.first(TABLE, id: id.to_s)&.[](:user)

        # Registered again by its owner, an id replaces its record;
        # Error for one another user holds (WebAuthn: a credential id is
        # refused when already registered), which would take theirs.
        # kept: what the record holds besides (Registered: public_key,
        # sign_count, label, discoverable, true unless said). Claimed
        # through the store's key on the id, else updated where it is
        # the owner's: never deleted and inserted again, which would
        # leave the id free between the two.
        def add(name, id:, **kept)
            @store.transaction do
                record = row(user!(name), id, kept)
                next if @store.claim(TABLE, record)
                mine = @store.update(TABLE, record.except(:id, :user),
                                     id:, user: record[:user])
                raise Error, "credential #{id} is another user's" unless
                    mine == 1
            end
        end

        # Every passkey of `name` gone (a lost device, a reset); how many.
        def clear(name) = @store.delete(TABLE, user: name.to_s)

        # The passkeys `name` keeps afterwards.
        def remove(name, id)
            @store.delete(TABLE, user: name.to_s, id: id.to_s)
            of(name)
        end

        # After an assertion verified against `found` (its Registered as
        # read): whether its counter is now `sign_count`, written where
        # the record still holds the counter it was verified against.
        # false where it moved meanwhile (another assertion verified
        # against the same counter won) or the key is gone. Never
        # creates one.
        def seen!(found, sign_count)
            @store.update(TABLE, { sign_count: sign_count.to_i },
                          user: found.user, id: found.id,
                          sign_count: found.sign_count) == 1
        end

        private

        # `name` as Users keeps it, whatever its case (Users#named), so
        # that the passkey is the user's and not a second spelling's;
        # Error for a name no user has, whose passkey a user added later
        # under it would inherit (a store need not hold a foreign key).
        def user!(name)
            Users.new(@store).named(name) or raise Error, "no user #{name}"
        end

        # The row of `name`'s passkey `id`, registered now.
        def row(name, id, kept)
            { id:, user: name, public_key: kept.fetch(:public_key),
              sign_count: kept.fetch(:sign_count).to_i,
              label: kept.fetch(:label), created_at: Stamp.ms(Time.now),
              discoverable: kept.fetch(:discoverable, true) ? true : false }
        end

        def entry(row)
            kept = Stamp.times(row.slice(*Registered.members), :created_at)
            Registered.new(**kept, discoverable: kept[:discoverable] != false)
        end
    end
end
