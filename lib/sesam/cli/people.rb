# frozen_string_literal: true

module Sesam
    class CLI
        # Users as they are: listed, shown whole, removed, and the LAN
        # addresses they are known at. What the application knows of each
        # besides (CLI#details) is under `details`, apart from sesam's.
        module People
            private

            def list(call)
                rows = users(call.store).list.filter_map do |user|
                    still(user.name, call.store) { row(call.store, user) }
                end
                report(rows) { listed(it, rows) }
            end

            def listed(view, rows)
                return "no user yet" if rows.empty?
                titles = rows.flat_map { it[:details].keys }.uniq
                view.table(["user", "password", "passkeys", "app", "keys",
                            "invited until", "addresses", *titles.map(&:to_s)],
                           rows.map { cells(view, it, titles) })
            end

            def cells(view, row, titles)
                [[row[:name], :name], view.yes(row[:password]),
                 view.count(row[:passkeys]), view.yes(row[:app]),
                 view.count(row[:keys]),
                 [view.moment(row[:invited_until]), :waiting],
                 row[:addresses].join(" "),
                 *titles.map { row[:details][it] }]
            end

            # A user as `list` says them: how many of each way in.
            def row(store, user)
                { name: user.name, created_at: user.created_at,
                  password: user.password, passkeys: user.passkeys,
                  app: !totps(store).of(user.name).nil?, keys: user.keys,
                  invited_until: user.invite, addresses: user.addresses,
                  details: details(user.name, store).to_h }
            end

            # One user: as listed, their keys and passkeys one by one.
            def show(call)
                store = call.store
                name = users(store).found!(call.name)
                user = users(store).list.find { it.name == name } or
                    raise Users::Error.new(:user_unknown, name:)
                whole = row(store, user).merge(
                    keys: keys_said(store, name),
                    passkeys: passkeys_said(store, name)
                )
                report(whole) { shown(it, whole) }
            end

            def shown(view, user)
                [view.title(user[:name]),
                 *view.pairs([*facts(view, user), *user[:details]]),
                 "", view.title("API keys"), *keys_lines(view, user[:keys]),
                 "", view.title("Passkeys"),
                 *passkeys_lines(view, user[:passkeys])]
            end

            def facts(view, user)
                { "added" => view.moment(user[:created_at]),
                  "password" => view.yes(user[:password]),
                  "app" => view.yes(user[:app]),
                  "invited until" =>
                      [view.moment(user[:invited_until]), :waiting],
                  "addresses" => user[:addresses].join(" ") }
            end

            def remove(call)
                change(call) do |name|
                    users(call.store).found!(name)
                    users(call.store).remove(name)
                end
                report({ user: call.name, removed: true }) do
                    "#{call.name} removed"
                end
            end

            def address_add(call)
                name, given = call.operands
                address = Networks.canonical(given)
                from = users(call.store).address_owner(address)
                about = { address:, from: (from unless from == name) }.compact
                change(call, **about) { users(call.store).address!(it, given) }
                report({ user: name, **about }) do
                    "#{name} is known at #{address}" \
                        "#{", #{from} no longer" if about[:from]}"
                end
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
