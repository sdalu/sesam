# frozen_string_literal: true

module Sesam
    class CLI
        # What the commands are written with, sesam's and an
        # application's alike: a change made and told, and what is said
        # of it.
        module Telling
            # What a change's block answers where it changed nothing, so
            # that nothing is told (#changed).
            NOTHING = Object.new.freeze

            private

            # `data` said: as JSON, or as the lines the block answers; written
            # out at once, so that an output closed, or a disk full, is this
            # command's failure (Unsaid) and not lost as it exits.
            def report(data)
                text = JSON.pretty_generate(View.json(data)) if @json
                printed(text || Array(yield(view)))
            end

            def printed(text)
                @out.puts(text)
                @out.flush
            rescue SystemCallError, IOError => e
                raise Unsaid, e.message
            end

            # The block's change, given `user` (nil for no one's), made and
            # told (#changed) in one transaction of `call`'s store; its value.
            # `about`: what it is made to; `command` and `options`: `call`'s
            # unless said. Kept where it was kept and what the application
            # does after it (an after_commit) failed.
            def change(call, user = call.name, command: call.command.words,
                       options: call.options, **about, &)
                change = Change.new(command:, user:, options:, about:)
                kept = keeping(call.store, change.user) do
                    [changing(call, change, &), there?(call, change.user)]
                end
                return kept.first if kept
                raise Error, "refused by the application: nothing changed"
            end

            # The block in a transaction of `store`: what it answers (a
            # change's value, and whether `user` is there); Kept where that
            # was kept and what waited for it (an after_commit) failed. A
            # change to `user` kept is noted (Undoing).
            def keeping(store, user)
                done = value = nil
                store.transaction do
                    store.after_commit { noted(user, *(done = value)) }
                    value = yield
                end
            rescue StandardError => e
                raise e unless done
                raise Kept, said_of(e)
            end

            # The block's value, `change` told unless it changed nothing.
            def changing(call, change)
                value = yield(change.user)
                changed(change, call.store) unless value.equal?(NOTHING)
                value
            end

            # The block's value, nil where `user` was removed from `store`
            # meanwhile; another the application's asks for is its error.
            def still(user, store)
                yield
            rescue Users::Error => e
                raise if e.said.code != :user_unknown ||
                         users(store).exists?(user)
                nil
            end
        end
    end
end
