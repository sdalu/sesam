# frozen_string_literal: true

module Sesam
    # Each user's TOTP enrolment (Totp), in the store: the shared secret
    # sealed (Totp#seal), never in clear, and the last step a code was
    # accepted for, so that a code is used once: a step accepted, no
    # code of it or before it counts again, at a sign-in or a
    # confirmation alike. One per user, each enrolment an id of its own
    # (Store.random_id): one removed and made again is another, whose
    # steps a code of the old secret spends nothing of. An enrolment
    # made or removed is a change of its user's way in
    # (Users#ways_changed!), in the write's transaction, which locks
    # the user's row before it writes theirs (Users#locked!).
    class Totps
        # An enrolment there already, for no user, or for a name spelled
        # otherwise than it is kept.
        class Error < Sesam::Error; end

        TABLE = :totps

        Enrolled = Data.define(:user, :id, :secret, :last_step, :created_at)

        # guarded: whether these write inside a Web::Change (Users#new).
        def initialize(store, guarded: false)
            @store = Sesam.store!(store)
            @guarded = guarded
        end

        # `name`'s enrolment, or nil; whatever the case of `name`,
        # Users::Error user_unknown for no such user (Users#found!), as
        # for #remove.
        def of(name)
            row = @store.first(TABLE, user: users.found!(name)) or
                return nil
            Enrolled.new(**Stamp.times(row.slice(*Enrolled.members),
                                       :created_at))
        end

        # `name` enrolled with `sealed` (Totp#seal): the Enrolled. Error
        # where they are already, are no user, or are kept under another
        # spelling (#spelled!), which the secret, sealed for the name
        # given, would not open for.
        def enrol(name, sealed)
            @store.transaction do
                user = spelled!(name)
                raise Error, "#{user} is enrolled already" if of(user)
                @store.insert(TABLE, { user:, id: Store.random_id,
                                       secret: sealed, last_step: 0,
                                       created_at: Stamp.ms(Time.now) })
                users.ways_changed!(user)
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
        def remove(name)
            @store.transaction do
                name = users.locked!(name)
                @store.delete(TABLE, user: name).tap do |gone|
                    users.ways_changed!(name) if gone.positive?
                end
            end
        end

        private

        # `name`, spelled as Users keeps it, its row locked
        # (Users#row_locked); Error else.
        def spelled!(name)
            kept = users.row_locked(name)&.[](:name) or
                raise Error, "no user #{name}"
            return kept if kept == name.to_s
            raise Error, "seal and enrol for #{kept}, the name kept, " \
                         "not #{name}"
        end

        def users = Users.new(@store, guarded: @guarded)
    end
end
