# frozen_string_literal: true

module Sesam
    class CLI
        # The options of a command and no other: OptionParser's own
        # (--version, --help) would exit the program, and one shortened
        # may be taken for another.
        class Options < OptionParser
            def initialize(...)
                super
                self.require_exact = true
            end

            def add_officious = nil
        end
        private_constant :Options

        # The switches of every command.
        EVERYS = %w[--json --help -h].freeze
        private_constant :EVERYS

        # A command as declared (Declared#command): its words ("key
        # add"), its operands as the usage says them ("NAME [ID]"), what
        # it does in a line, its options (a key => what OptionParser#on
        # takes), and whether it only reads.
        Command = Data.define(:words, :operands, :does, :options, :reads) do
            # The switches `spec` declares: "--for" of "--for DURATION",
            # "-x" of "-x", as OptionParser finds them: a long one in any
            # case, "_" as "-", and what "no-" says no to.
            def self.switches(spec)
                Array(spec).grep(String).filter_map do |text|
                    long = text[/\A--(?:\[no-\]|no-)?([\w-]+)/i, 1]
                    next text[/\A-\w/] unless long
                    "--#{long.downcase.tr("_", "-")}"
                end
            end

            # Whether it takes `key`, or a switch of `spec`, already:
            # --json, --help and -h are every command's.
            def takes?(key, spec)
                taken = options.values.flat_map { Command.switches(it) }
                options.key?(key) ||
                    Command.switches(spec).intersect?(EVERYS + taken)
            end

            # The first of its options it could not take besides the
            # others, nil for none.
            def clashing
                options.keys.find do |key|
                    with(options: options.except(key))
                        .takes?(key, options[key])
                end
            end

            # The method that performs it: key_add, given the Call.
            def action = words.tr(" -", "__").to_sym

            # Whether its first operand is a user's name.
            def names_user? = %w[NAME [NAME]].include?(operands[/\S+/])

            # [its options by key, its operands] read off `args`; Usage
            # for a wrong number of operands. One with no option takes
            # every word as an operand: a passkey's id may begin with "-".
            def parsed(args)
                given = {}
                rest = options.empty? ? bare(args) : parser(given).parse(args)
                return [given, rest] if count.cover?(rest.size)
                wanted = operands.empty? ? "nothing" : operands
                raise Usage, "#{words}: #{wanted} wanted after it"
            end

            def parser(given = {})
                Options.new do |parser|
                    options.each do |key, spec|
                        parser.on(*spec) { given[key] = it }
                    end
                end
            end

            private

            def bare(args)
                at = args.index("--") or return args
                args[...at] + args[(at + 1)..]
            end

            # How many operands it takes, those in brackets left out or
            # not.
            def count
                named = operands.split
                (named.count { !it.start_with?("[") })..named.size
            end
        end

        # How a class of commands says what they are: sesam's own
        # (cli/commands.rb), then an application's below it, which adds
        # commands, gives sesam's an option more, and leaves out those it
        # has no use for. Each class starts from its parent's.
        module Declared
            WORDS = /\A[a-z][a-z0-9-]*(?: [a-z][a-z0-9-]*)?\z/

            # `words` a command, performed by the method of that name
            # (key_add for "key add"), given the Call. One declared
            # already is declared anew. Error for words no line would
            # find, whose method is a hook's or another command's, or for
            # an option no line would give it.
            def command(words, operands = "", does:, options: {},
                        reads: false)
                named!(words)
                made = Command.new(words:, operands:, does:, options:, reads:)
                refused = unfit(made)
                raise Error, "command: #{words}: #{refused}" if refused
                commands[words] = made
            end

            # The command `words` takes an option more, `key` in the
            # Call's options: `spec` is what OptionParser#on takes. Error
            # for a key or a switch it has already.
            def option(words, key, *spec)
                kept = commands.fetch(words) do
                    raise Error, "option: no command #{words}"
                end
                if kept.takes?(key, spec)
                    raise Error, "option: #{key}, #{spec.first}: there " \
                                 "already in #{words}"
                end
                commands[words] =
                    kept.with(options: kept.options.merge(key => spec))
            end

            # No command `words`, nor any that begins with them ("key").
            def without(*words)
                words.each do |word|
                    gone = commands.keys.select { under?(it, word) }
                    raise Error, "without: no command #{word}" if gone.empty?
                    gone.each { commands.delete(it) }
                end
            end

            # The commands by their words, in the order declared.
            def commands
                @commands ||= self == CLI ? {} : superclass.commands.dup
            end

            # [the command `words` begin with, the words after it], nil
            # for none.
            def found(words)
                [2, 1].each do |size|
                    command = commands[words.first(size).join(" ")] or next
                    return [command, words.drop(size)]
                end
                nil
            end

            # Error where a method of an application's, its modules'
            # among them, takes the place of one of sesam's that is
            # neither a hook (HOOKS) nor a command's: sesam's commands
            # would call it for theirs.
            def own!
                taken = sesams.reject { sesams?(instance_method(it).owner) }
                return if taken.empty?
                raise Error, "#{self}: #{taken.sort.join(", ")}: sesam's " \
                             "own, name yours otherwise"
            end

            # What is said of `words` that name no command.
            def unknown(words)
                return "say what to do" if words.empty?
                under = commands.keys.select { under?(it, words.first) }
                verbs = under.map { it.split.last }
                return "no command #{words.first}" if verbs.empty?
                "#{words.first}: which of #{verbs.join(", ")}"
            end

            private

            # Why `made` could not be performed as declared, nil where it
            # could.
            def unfit(made)
                return "a hook's name" if [*HOOKS, :run].include?(made.action)
                other = commands.values.find do |known|
                    known.action == made.action && known.words != made.words
                end
                return "performed as #{other.words} is" if other
                clash = made.clashing
                "its option #{clash} is another's, or every command's" if clash
            end

            def named!(words)
                if HELP.include?(words.split.first)
                    raise Error, "command: #{words}: help is the usage"
                end
                return if WORDS.match?(words)
                raise Error, "command: a word or two in lower case, " \
                             "not #{words.inspect}"
            end

            # The methods of sesam's an application may not have.
            def sesams
                mine = CLI.private_instance_methods + CLI.instance_methods
                mine.select { sesams?(CLI.instance_method(it).owner) } -
                    HOOKS - CLI.commands.values.map(&:action)
            end

            def sesams?(owner)
                owner == CLI || owner.name.to_s.start_with?("Sesam::CLI::")
            end

            def under?(words, word) = "#{words} ".start_with?("#{word} ")
        end
    end
end
