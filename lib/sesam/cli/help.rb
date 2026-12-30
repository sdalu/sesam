# frozen_string_literal: true

module Sesam
    class CLI
        # The usage, made of what is declared, and a command line not
        # read, answered with it.
        module Help
            NOTE = "--json, anywhere: the output as JSON. Secrets are shown " \
                   "once, and read from no argument."

            private

            # Asked for: every command, or those `words` begin.
            def helped(words)
                @out.puts(view.usage(usage(words), @out))
                @out.flush
                DONE
            end

            def asks_help?(rest)
                rest.take_while { it != "--" }.intersect?(%w[--help -h])
            end

            # A mistake: what, then the usage of `command` or of all.
            def misused(error, command)
                @err.puts(complaint_of(error.message,
                                       usage(command&.words.to_s.split)))
                MISUSED
            end

            def usage(words)
                one, = self.class.found(words)
                return usage_of(one) if one
                all = self.class.commands.values
                group = all.select { it.words.split.first == words.first }
                group = all if group.empty?
                usage_of_all(group)
            end

            def usage_of_all(commands)
                heads = commands.map { [it.words, it.operands].join(" ").strip }
                wide = heads.map(&:size).max
                ["Usage: #{@program} COMMAND [OPTIONS]", "",
                 *heads.zip(commands).map do |head, command|
                     "  #{head.ljust(wide)}  #{command.does}"
                 end, "", "#{@program} help COMMAND: its options.", NOTE,
                 *usage_notes]
            end

            def usage_of(command)
                head = [@program, command.words, command.operands,
                        ("[OPTIONS]" if command.options.any?)]
                       .reject { it.to_s.empty? }.join(" ")
                ["Usage: #{head}", "", "  #{command.does}",
                 *(["", *switches(command)] if command.options.any?)]
            end

            def switches(command)
                command.parser.summarize.map(&:chomp)
            end
        end
    end
end
