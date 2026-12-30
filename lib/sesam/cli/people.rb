# frozen_string_literal: true

module Sesam
    class CLI
        # Users as they are: listed, shown whole, removed. What the
        # application knows of each besides (CLI#details) is under
        # `details`, apart from sesam's.
        module People
            TITLES = ["user", "locked since", "password", "passkeys", "app",
                      "keys", "invited until", "addresses"].freeze

            private

            def list(call)
                wide = call.options[:wide]
                rows = users_held(call.store).filter_map do |user|
                    still(user.name, call.store) do
                        row(call.store, user, whole: wide || @json)
                    end
                end
                report(rows) { listed(it, rows, wide) }
            end

            # Every user (Users#list), an invitation open by the clock.
            def users_held(store) = users(store).list(now: @clock.now)

            # Every column where `wide`, else those a user fills.
            def listed(view, rows, wide)
                return "no user yet" if rows.empty?
                titles = rows.flat_map { it[:details].keys }.uniq
                table = [[*TITLES, *titles.map(&:to_s)],
                         rows.map { cells(view, it, titles) }]
                table = view.filled(*table) unless wide
                view.table(*table)
            end

            def cells(view, row, titles)
                [*who(view, row), view.yes(row[:password]),
                 view.count(row[:passkeys]), view.yes(row[:app]),
                 view.count(row[:keys]),
                 [view.moment(row[:invited_until]), :waiting],
                 row[:addresses].join(" "),
                 *titles.map { row[:details][it] }]
            end

            def who(view, row)
                [[row[:name], :name], [view.moment(row[:locked_at]), :error]]
            end

            # What the application knows of the user `name`, all of it
            # where `whole`: a plain `list` asks for no more than it shows.
            def details_of(name, store, whole)
                held = details(name, store).to_h
                return held unless whole
                held.merge(wide_details(name, store).to_h)
            end

            # A user as `list` says them: how many of each way in.
            def row(store, user, whole: true)
                { name: user.name, created_at: user.created_at,
                  locked_at: user.locked,
                  password: user.password, passkeys: user.passkeys,
                  app: !totps(store).of(user.name).nil?, keys: user.keys,
                  invited_until: user.invite, addresses: user.addresses,
                  details: details_of(user.name, store, whole) }
            end

            # One user: as listed, their keys and passkeys one by one.
            def show(call)
                store = call.store
                name = users(store).found!(call.name)
                whole = whole(store, name)
                report(whole) { shown(it, whole) }
            end

            def whole(store, name)
                user = users_held(store).find { it.name == name } or
                    raise Users::Error.new(:user_unknown, name:)
                row(store, user).merge(keys: keys_said(store, name),
                                       passkeys: passkeys_said(store, name),
                                       sections: sections_said(store, name))
            end

            def sections_said(store, name)
                sections(name, store).to_h.each do |title, held|
                    next if held.is_a?(Array)
                    raise Error, "sections: #{title}: a #{held.class}, not " \
                                 "an Array"
                end
            end

            def shown(view, user)
                [view.title(user[:name]),
                 *view.pairs([*facts(view, user), *user[:details]]),
                 "", view.title("API keys"), *keys_lines(view, user[:keys]),
                 "", view.title("Passkeys"),
                 *passkeys_lines(view, user[:passkeys]),
                 *user[:sections].flat_map do |title, held|
                     ["", view.title(view.plain(title)), *section(view, held)]
                 end]
            end

            # `held`, a section's: rows, under the names they have, or
            # lines.
            def section(view, held)
                return ["none"] if held.empty?
                return held.map { view.plain(it) } unless
                    held.all?(Hash)
                names = held.flat_map(&:keys).uniq
                view.table(names, held.map { it.values_at(*names) })
            end

            def facts(view, user)
                { "added" => view.moment(user[:created_at]),
                  "locked since" => [view.moment(user[:locked_at]), :error],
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
        end
    end
end
