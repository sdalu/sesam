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
            # command's failure (SystemCallError) and not lost as it exits.
            def report(data)
                text = JSON.pretty_generate(View.json(data)) if @json
                @out.puts(text || Array(yield(view)))
                @out.flush
            end

            # The block's change, given `user` (nil for no one's), made and
            # told (#changed) in one transaction of `call`'s store; its value.
            # `about`: what it is made to; `command` and `options`: `call`'s
            # unless said. Kept where it was kept and what the application
            # does after it (an after_commit) failed.
            def change(call, user = call.name, command: call.command.words,
                       options: call.options, **about, &)
                change = Change.new(command:, user:, options:, about:)
                kept = keeping(call.store) { changing(call, change, &) }
                return kept.first if kept
                raise Error, "refused by the application: nothing changed"
            end

            # The block in a transaction of `store`: its value; Kept where
            # that was kept and what waited for it (an after_commit)
            # failed.
            def keeping(store)
                done = false
                store.transaction do
                    store.after_commit { done = true }
                    yield
                end
            rescue StandardError => e
                raise e unless done
                raise Kept, said_of(e)
            end

            # [the block's value], `change` told unless it changed nothing.
            def changing(call, change)
                value = yield(change.user)
                changed(change, call.store) unless value.equal?(NOTHING)
                [value]
            end

            # What was made for `user` and shown to no one taken back by
            # the block, told as `command` with no option of the call's;
            # taken back all the same where the application refuses to be
            # told. Nothing where the user is not there: it was not kept.
            def taken_back(call, user, command:, **about, &undo)
                return unless users(call.store).exists?(user)
                change(call, user, command:, options: {}, **about, &undo)
            rescue StandardError
                yield(user)
            end

            # The block's value; `undo` called where it was left before its
            # end (an error, an interrupt): what nobody was shown opens
            # nothing.
            def shown_or(undo)
                value = yield
                done = true
                value
            ensure
                undo.call unless done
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
