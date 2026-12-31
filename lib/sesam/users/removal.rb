# frozen_string_literal: true

module Sesam
    class Users
        # A user removed, all that is theirs with them (Users).
        module Removal
            # The user gone, and with them their keys, invitations, passkeys
            # and sessions (whoever reads a session asks whether its name
            # exists). Taken here, in one transaction: a store need not
            # cascade. The user's row locked first, as wherever theirs is
            # written with it: a spend holding it is waited for, never met
            # half way.
            def remove(name)
                @store.transaction do
                    name = held!(name)
                    sessions_gone(name)
                    OWNED.each { @store.delete(it, user: name) }
                    @store.delete(:users, name:)
                end
            end

            # `name` removed, while the invitation `token` is there still:
            # a user just added, whose link reached no one. False, and
            # nothing removed, once it was spent or another took its
            # place, or for no such user: they are someone's by then.
            def remove_invited(name, token)
                @store.transaction do
                    next false unless row_held(name)
                    next false if withdraw_invitation(token).zero?
                    remove(name)
                    true
                end
            end
        end
    end
end
