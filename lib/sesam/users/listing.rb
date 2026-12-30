# frozen_string_literal: true

module Sesam
    class Users
        # All users at once (Users#list), as an administrator's page
        # shows them: each read on its own, so that one removed while
        # the listing runs is left out rather than end it.
        module Listing
            # Each user: password set or not, keys, passkeys, an
            # invitation open (its expiry), nil for none, since when
            # they are locked, nil for not. A user removed
            # while the listing runs is left out of it.
            def list(now: Time.now)
                @store.all(:users, order: [:name])
                      .filter_map { listed(it, now) }
            end

            private

            # #row_of, nil for a user removed since `row` was read.
            def listed(row, now)
                row_of(row, now)
            rescue Error => e
                raise unless e.said.code == :user_unknown
                nil
            end

            def row_of(row, now)
                name = row[:name]
                Row.new(**Stamp.times(row.slice(:name, :created_at),
                                      :created_at),
                        password: !row[:password].nil?,
                        keys: @store.count(:user_keys, user: name),
                        passkeys: @store.count(:passkeys, user: name),
                        invite: Stamp.time(open_invites(name, now).first
                                           &.[](:expires_at)),
                        addresses: addresses_of(name),
                        locked: Stamp.time(row[:locked_at]))
            end
        end
    end
end
