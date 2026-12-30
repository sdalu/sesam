# frozen_string_literal: true

module Sesam
    class CLI
        # What a run changed and could not finish: taken back where a
        # secret was shown to no one, and said to be kept, or undone, as
        # it is.
        module Undoing
            private

            # Nothing changed yet, nor left undone.
            def begun
                @kept = []
                @undoing = false
                @left = nil
            end

            # A change to `user` kept, `value` its block's in an Array; or
            # undone, where it is an undoing's.
            def noted(user, value)
                name = user.to_s.downcase
                if @undoing
                    @kept -= [name]
                elsif !value.first.equal?(Telling::NOTHING)
                    @kept |= [name]
                end
            end

            # The block's value; `undo` called where it was left before its
            # end (an error, an interrupt): what nobody was shown opens
            # nothing. An undoing that fails is said after why it was
            # called (#left_said).
            def shown_or(undo)
                before = @kept
                value = yield
                done = true
                value
            ensure
                undone(undo, before) unless done
            end

            # What was kept is then what was `before`.
            def undone(undo, before)
                undoing(&undo)
                @kept = before
            rescue StandardError => e
                @left = said_of(e)
            end

            def undoing
                @undoing = true
                yield
            ensure
                @undoing = false
            end

            # What this run made for `user` and showed no one taken back by
            # the block, told as `command` with no option of the call's;
            # taken back all the same where the application refuses to be
            # told. Nothing where this run kept no change to them (a name
            # taken already is another's), or they are gone.
            def taken_back(call, user, command:, **about, &undo)
                name = user.to_s.downcase
                return unless @kept.include?(name)
                if users(call.store).exists?(user)
                    undoing { told_undone(call, user, command, about, &undo) }
                end
                @kept -= [name]
            end

            # The undoing kept, its notice's failure is not its own.
            def told_undone(call, user, command, about, &undo)
                change(call, user, command:, options: {}, **about, &undo)
            rescue Kept
                nil
            rescue StandardError
                undo.call(user)
            end

            # What `error` says, and what became of the change before it.
            def outcome(error)
                kept = error.is_a?(Kept)
                return said_of(error) if kept == @kept.any?
                return undone_text(error.why) if kept
                "the change is kept, but #{unfinished(error)}: " \
                    "#{said_of(error)}"
            end

            def undone_text(why)
                "what the application does after the change failed: #{why}; " \
                    "the change is undone"
            end

            def unfinished(error)
                return "was not printed" if error.is_a?(Unsaid)
                "what follows it failed"
            end

            # ", and is withdrawn...", unless what was made is there still.
            def unless_left(text) = @left ? "" : text

            def left_said
                return unless @left
                @err.puts(view.complaint(@program, "undoing it failed " \
                                                   "(#{@left}): what was " \
                                                   "made is there still"))
            end
        end
    end
end
