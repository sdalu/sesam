# frozen_string_literal: true

require "sesam/password"

module Sesam
    class Users
        # A user's password, kept as its scrypt hash (Password): set,
        # removed, and checked in the time a real check takes, for a
        # name unknown too.
        module Passwords
            def password!(name, password)
                name = found!(name)
                refusal = Password.refusal(password)
                raise Error.new(refusal.code, **refusal.values) if refusal
                @store.update(:users, { password: Password.digest(password) },
                              name:)
            end

            # `name`'s password gone, even their last way in: sessions are
            # left to the caller to end. Nothing to check, a password not
            # being set.
            def unpassword!(name)
                name = found!(name)
                @store.update(:users, { password: nil }, name:)
            end

            def password?(name) = !get(:users, :password, name: name.to_s).nil?

            # Whether `password` is `name`'s, whatever its case; false for
            # no such user or no password, after as much work as a real
            # check, and the same reads: one, of the row by its name's
            # key. A right password kept at another cost than
            # Password::COST is kept again at it.
            def password_match?(name, password)
                row = row_named(name)
                kept = row&.[](:password)
                return Password.match?(password, DECOY) && false unless kept
                matched = Password.match?(password, kept)
                rehash(row, password) if matched
                matched
            end

            # What an unknown name is checked against, so that it takes the
            # time a known one does.
            DECOY = Password.digest("not a password, ever")
            private_constant :DECOY

            private

            # `row`'s password digested again at Password::COST where it
            # is at another, in one update where it is still as read: a
            # password set meanwhile stays.
            def rehash(row, password)
                return if Password.current?(row[:password])
                @store.update(:users, { password: Password.digest(password) },
                              name: row[:name], password: row[:password])
            end
        end
    end
end
