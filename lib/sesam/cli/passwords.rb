# frozen_string_literal: true

module Sesam
    class CLI
        # A user's password set for them, or taken away, and their
        # sessions ended. With a password their sessions end too, and
        # what others hold in their name: whoever has their account set
        # back may not be alone in it.
        module Passwords
            private

            def password(call)
                users(call.store).found!(call.name)
                typed = typed_password(call.options)
                password_changed(call, typed)
                report({ user: call.name, password: !typed.nil?,
                         signed_out: true }) do
                    "#{call.name}'s password #{typed ? "set" : "removed"}, " \
                        "their sessions ended"
                end
            end

            # Hashed before the transaction, where it will be taken: that
            # refuses the others.
            def password_changed(call, typed)
                digest = Password.digest(typed) if typed &&
                                                   !Password.refusal(typed)
                users = users(call.store)
                change(call) do |name|
                    users.password!(name, typed, digest:) if typed
                    users.unpassword!(name) unless typed
                    signed_out!(users, name)
                end
            end

            # Typed twice on the terminal, unseen, or a line of standard
            # input; nil with --remove. Read before the store is written:
            # no lock waits for someone typing.
            def typed_password(options)
                if options[:remove]
                    return unless options[:stdin]
                    raise Usage, "--remove reads no password: no --stdin"
                end
                given = options[:stdin] ? @input.gets.to_s.chomp : typed_twice
                Text.utf8(given) or raise Error, "what was typed is no text"
            end

            def typed_twice
                terminal = IO.console if @input.tty?
                unless terminal
                    raise Error, "no terminal to type it on: --stdin"
                end
                same!(terminal.getpass("New password: "),
                      terminal.getpass("Again: "))
            end

            # `typed`, where it was typed twice. ^D at a prompt answers
            # nil, which is no password, and never --remove.
            def same!(typed, again)
                unless typed && again
                    raise Error, "nothing typed: nothing changed"
                end
                return typed if again == typed
                raise Error, "the two differ"
            end

            def signout(call)
                gone = change(call) do |name|
                    signed_out!(users(call.store), name)
                    passkeys(call.store).clear(name) if call.options[:passkeys]
                end
                with = { passkeys_removed: gone }.compact
                report({ user: call.name, signed_out: true, **with }) do
                    "#{call.name} signed out everywhere" \
                        "#{", #{gone} passkey(s) removed" if gone}"
                end
            end

            def signed_out!(users, name)
                users.end_sessions!(name)
                users.end_given!(name)
            end
        end
    end
end
