# frozen_string_literal: true

module Sesam
    # Each user's TOTP enrolment (Totp), in the store: the shared secret
    # sealed (Totp#seal), never in clear, and the last step a code was
    # accepted for, so that a code is used once: a step accepted, no
    # code of it or before it counts again, at a sign-in or a
    # confirmation alike. One per user, each enrolment an id of its own
    # (Store.random_id): one removed and made again is another, whose
    # steps a code of the old secret spends nothing of.
    class Totps
        # An enrolment there already, or for no user.
        class Error < Sesam::Error; end

        TABLE = :totps

        Enrolled = Data.define(:user, :id, :secret, :last_step, :created_at)

        def initialize(store)
            @store = Sesam.store!(store)
        end

        # `name`'s enrolment, or nil.
        def of(name)
            row = @store.first(TABLE, user: name.to_s) or return nil
            Enrolled.new(**Stamp.times(row.slice(*Enrolled.members),
                                       :created_at))
        end

        # `name` enrolled with `sealed` (Totp#seal), under the name as
        # Users keeps it, whatever its case (Users#named): the Enrolled.
        # Error where they are already, or are no user.
        def enrol(name, sealed)
            @store.transaction do
                user = Users.new(@store).named(name) or
                    raise Error, "no user #{name}"
                raise Error, "#{user} is enrolled already" if of(user)
                @store.insert(TABLE, { user:, id: Store.random_id,
                                       secret: sealed, last_step: 0,
                                       created_at: Stamp.ms(Time.now) })
                of(user)
            end
        end

        # Whether `step` was not used yet for `enrolled` (an Enrolled,
        # the one its code was checked against), a later one than any
        # before; used from now on, the secret kept as `resealed` where
        # given (Totp#resealed: under the current key). Two at once, one
        # wins: the update is where the user, the id and the last step
        # read are still so.
        def spend!(enrolled, step, resealed: nil)
            mine = { user: enrolled.user, id: enrolled.id }
            kept = { last_step: step, **({ secret: resealed } if resealed) }
            @store.transaction do
                row = @store.first(TABLE, **mine)
                next false unless row && step > row[:last_step].to_i
                @store.update(TABLE, kept,
                              **mine, last_step: row[:last_step]) == 1
            end
        end

        # `name`'s enrolment gone; how many there were (0 or 1).
        def remove(name) = @store.delete(TABLE, user: name.to_s)
    end
end
