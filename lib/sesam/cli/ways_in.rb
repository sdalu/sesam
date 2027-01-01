# frozen_string_literal: true

module Sesam
    class CLI
        # What a user signs in with, or a program sends, besides a
        # password: API keys, passkeys, an authenticator app.
        module WaysIn
            # What is said of a passkey: never its public key.
            PASSKEY = %i[id label discoverable created_at used_at].freeze

            private

            def key_add(call)
                given = { label: call.options[:label], now: @clock.now }
                secret = nil
                shown_or(-> { key_taken_back(call, secret) if secret }) do
                    change(call) { secret = users(call.store).key(it, **given) }
                    key_said(call.name, secret)
                end
            rescue Kept, Unsaid => e
                gone = unless_left(", and is removed: add another")
                raise Error, "#{call.name}'s key was not shown " \
                             "(#{e.why})#{gone}"
            end

            def key_said(name, secret)
                report({ user: name, key: secret }) do |view|
                    ["#{name}'s new key, shown this once:",
                     view.paint(secret, :secret),
                     "A program sends it as Authorization: Bearer KEY."]
                end
            end

            # The key `secret` gone, told as a key removed.
            def key_taken_back(call, secret)
                digest = OpenSSL::Digest.hexdigest("SHA256", secret)
                id = call.store.first(:user_keys, digest:)&.[](:id) or return
                taken_back(call, call.name, command: "key remove",
                                            id: id.to_s) do
                    call.store.delete(:user_keys, id:)
                end
            end

            def key_list(call)
                rows = keys_said(call.store, call.name)
                report(rows) { keys_lines(it, rows) }
            end

            def keys_said(store, name)
                users(store).keys_of(name).map { it.to_h.except(:user) }
            end

            def keys_lines(view, rows)
                return ["none"] if rows.empty?
                cells = rows.map do |row|
                    [row[:id], view.day(row[:created_at]), row[:label]]
                end
                view.table(%w[id added label], cells)
            end

            def key_remove(call)
                name, id = call.operands
                id = Integer(id, 10).to_s if id.match?(/\A\d+\z/)
                change(call, id:) { users(call.store).unkey(it, id) }
                report({ user: name, removed: id }) do
                    "#{name}'s key #{id} removed"
                end
            end

            def passkey_list(call)
                rows = passkeys_said(call.store, call.name)
                report(rows) { passkeys_lines(it, rows) }
            end

            def passkeys_said(store, name)
                passkeys(store).of(name).map { it.to_h.slice(*PASSKEY) }
            end

            def passkeys_lines(view, rows)
                return ["none"] if rows.empty?
                cells = rows.map do |row|
                    [row[:id], view.day(row[:created_at]),
                     view.day(row[:used_at]),
                     row[:discoverable] ? "passkey" : "security key",
                     row[:label]]
                end
                view.table(%w[id added used kind label], cells)
            end

            def passkey_remove(call)
                name, id = call.operands
                passkeys = passkeys(call.store)
                change(call, id:) do |user|
                    passkeys.find(user, id) or
                        raise Error, "#{user} has no passkey #{id}"
                    passkeys.remove(user, id)
                end
                report({ user: name, removed: id }) do
                    "#{name}'s passkey #{id} removed"
                end
            end

            def app_remove(call)
                change(call) do |user|
                    next unless totps(call.store).remove(user).zero?
                    raise Error, "#{user} has no authenticator app"
                end
                report({ user: call.name, app: false }) do
                    "#{call.name}'s authenticator app removed"
                end
            end
        end
    end
end
