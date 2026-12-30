# frozen_string_literal: true

module Sesam
    class CLI
        # What a run changed and could not finish: taken back where a
        # secret was shown to no one, and said to be kept, or undone, as
        # it is.
        module Undoing
            private

            # Nothing changed yet, nor left undone. @kept: whom the run
            # changed and did not undo, and whether each was a user then.
            def begun
                @kept = {}
                @undoing = @unseen = false
                @left = nil
            end

            # A change to `user` kept, `value` its block's; or undone, where
            # it is an undoing's.
            def noted(user, value, there)
                name = user.to_s.downcase
                if @undoing
                    @kept = @kept.except(name)
                elsif !value.equal?(Telling::NOTHING)
                    @kept = @kept.merge(name => there)
                end
            end

            def there?(call, user) = users(call.store).exists?(user.to_s)

            # The block's value; `undo` called where it was left before its
            # end (an error, an interrupt): what nobody was shown opens
            # nothing. An undoing that fails is said after why it was
            # called (#left_said).
            def shown_or(undo)
                before = @kept
                @kept = {}
                value = yield
                done = true
                value
            ensure
                undone(undo) unless done
                @kept = before.merge(@kept)
            end

            # `undo` run; @unseen where the run changed something and no
            # change nor #taken_back says that any of it is undone. A
            # change of its own whose notice failed is kept.
            def undone(undo)
                made = @kept
                undoing(&undo)
                @unseen ||= made.any? && @kept == made
            rescue Kept
                nil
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
            # taken already is another's), or where they are gone since.
            def taken_back(call, user, command:, **about, &undo)
                name = user.to_s.downcase
                return unless @kept.key?(name)
                unless @kept[name] && !there?(call, user)
                    undoing { told_undone(call, user, command, about, &undo) }
                end
                @kept = @kept.except(name)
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
                return unseen_text(error) if @unseen && @kept.any?
                return said_of(error) if kept == @kept.any?
                return undone_text(error.why) if kept
                "the change is kept, but #{unfinished(error)}: " \
                    "#{said_of(error)}"
            end

            def undone_text(why)
                "what the application does after the change failed: #{why}; " \
                    "the change is undone"
            end

            def unseen_text(error)
                why = error.is_a?(Kept) ? error.why : said_of(error)
                "#{why}; the change was made, then its undoing run, which " \
                    "did not say what it undid: see what is left"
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
