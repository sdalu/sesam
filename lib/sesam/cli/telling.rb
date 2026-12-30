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
            # `about`: what it is made to; `command`: its words, `call`'s
            # unless it is another's.
            def change(call, user = call.name, command: call.command.words,
                       **about)
                kept = call.store.transaction do
                    value = yield(user)
                    told = { command:, user:, options: call.options, about: }
                    unless value.equal?(NOTHING)
                        changed(Change.new(**told), call.store)
                    end
                    [value]
                end
                return kept.first if kept
                raise Error, "refused by the application: nothing changed"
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

            # The block, which undoes and tells it; `undo` alone where the
            # application refuses to be told.
            def told_or(undo)
                yield
            rescue StandardError
                undo.call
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
