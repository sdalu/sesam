# frozen_string_literal: true

module Sesam
    class Users
        # A user locked (Users): kept out by every way in until unlocked,
        # what they hold (a password, passkeys, an app, keys, addresses)
        # left as it is. No identity is read of them (Users#identity,
        # #password_identity, #key_identity, Credential), so that each
        # way in refuses them as it does a wrong proof, and says nothing
        # of a lock. What was given out ends for good: their sessions,
        # what others hold in their name, their open invitation.
        module Locking
            # `name` locked, since `now`; false where they were already,
            # nothing changed.
            def lock!(name, now: Time.now)
                @store.transaction do
                    name = held!(name)
                    next false if locked?(name)
                    withdraw(name, now)
                    turned!(name, Stamp.ms(now)) == 1
                end
            end

            # `name` let in again, by what they still hold; false where
            # they were not locked. What was given for them meanwhile
            # opens nothing.
            def unlock!(name)
                @store.transaction do
                    name = held!(name)
                    next false unless locked?(name)
                    withdraw(name, Time.now)
                    turned!(name, nil) == 1
                end
            end

            def locked?(name) = !row_found!(name)[:locked_at].nil?

            private

            # `name` locked since `since`, nil for not, their generations
            # new: what was given out before ends, and unlocked, what the
            # application gave meanwhile.
            def turned!(name, since)
                gens = %i[sessions_gen given_gen ways_gen]
                       .to_h { [it, Store.random_id] }
                @store.delete(:user_sessions, user: name)
                @store.update(:users, { locked_at: since, **gens }, name:)
            end

            # Error (user_locked) for one locked.
            def unlocked!(name)
                raise Error.new(:user_locked, name:) if locked?(name)
            end
        end
    end
end
