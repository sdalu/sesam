# frozen_string_literal: true

module Sesam
    class CLI
        # The LAN addresses users are known at.
        module Addresses
            private

            def address_add(call)
                name, given = call.operands
                address = Networks.canonical(given)
                from = users(call.store).address_owner(address)
                about = { address:, from: (from unless from == name) }.compact
                change(call, **about) { known_at!(call.store, it, given) }
                report({ user: name, **about }) do
                    "#{name} is known at #{address}" \
                        "#{", #{from} no longer" if about[:from]}"
                end
            end

            def known_at!(store, user, given)
                users(store).address!(user, given, now: @clock.now)
            end

            def address_remove(call)
                name, given = call.operands
                address = Networks.canonical(given)
                change(call, address:) do |user|
                    users(call.store).unaddress!(user, given)
                end
                report({ user: name, removed: address }) do
                    "#{name} is no longer known at #{address}"
                end
            end

            def address_list(call)
                users = users(call.store)
                names = call.name ? [users.found!(call.name)] : users.names
                rows = names.flat_map do |user|
                    (still(user, call.store) { users.addresses_of(user) } || [])
                        .map { { address: it, user: } }
                end
                report(rows) do |view|
                    next "no address known" if rows.empty?
                    view.table(%w[address user], rows.map(&:values))
                end
            end
        end
    end
end
