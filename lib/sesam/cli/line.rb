# frozen_string_literal: true

module Sesam
    class CLI
        # A line read, and the command it says performed on the store.
        module Line
            private

            # The command `argv` says, performed; its status.
            def answered(argv)
                words = words_of(argv)
                return helped(words.drop(1)) if HELP.include?(words.first)
                command, rest = self.class.found(words)
                raise Usage, self.class.unknown(words) unless command
                return helped(words) if asks_help?(rest)
                performed(command, rest)
                DONE
            rescue Usage, OptionParser::ParseError => e
                misused(e, command)
            end

            # The words of `argv`, --json noted and taken off.
            def words_of(argv)
                words = argv.map(&:to_s)
                @json = json!(words)
                words.map do |given|
                    Text.utf8(given) or raise Usage, "#{given.dump}: no text"
                end
            end

            def performed(command, rest)
                options, operands = command.parsed(rest)
                ran = false
                opened(command) do |store|
                    ran = true
                    kept_by!(store, command)
                    operands = as_kept(store, command, operands)
                    __send__(command.action,
                             Call.new(command:, store:, operands:, options:))
                end
                ran or raise Error, "the store was not opened"
            end

            # `operands`, the user's name as kept, whatever its case here; as
            # given for no such user.
            def as_kept(store, command, operands)
                return operands unless command.names_user? && operands.any?
                name, *others = operands
                [users(store).named(name) || name, *others]
            end

            # --json taken off `words`, before a "--"; nil where it is not
            # there.
            def json!(words)
                at = words.index { %w[--json --].include?(it) }
                words.delete_at(at) if at && words[at] == "--json"
            end

            # What `error` says; of a database's, its own words, not the
            # statement after them, which may hold what is kept.
            def said_of(error)
                return error.message unless database.any? { error.is_a?(it) }
                error.message.lines.first.to_s.chomp.chomp(":")
            end

            def complained(error)
                @err.puts(complaint_of(outcome(error)))
                REFUSED
            end

            # `said`, what went wrong, as it is printed: the application's
            # JSON where it is asked for and has any, else text, `usage`
            # below it.
            def complaint_of(said, usage = nil)
                (json_error(Text.shown(said), usage) if @json) ||
                    [view.complaint(@program, said),
                     *(["", *view.usage(usage, @err)] if usage)]
            end
        end
    end
end
