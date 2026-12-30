# frozen_string_literal: true

require "cli_support"

# Commands that fail once their change is made: one of an application's,
# and sesam's with their output closed.
module CLIPrograms
    include CLISupport

    # Written, then failing as it is flushed: a pipe closed.
    class Closed < StringIO
        def flush = raise(Errno::EPIPE)
    end

    # A program by the name of its label, its key shown once; its notice
    # of each change fails where `failing` says its command.
    class Programs < AppUsers
        command "program add", "LABEL", does: "a program's key"

        class << self
            attr_accessor :failing, :meanwhile
        end

        private

        def program_add(call)
            name = "program-#{call.operands.first}"
            shown_or(-> { gone(call, name) }) do
                key = change(call, name) do |user|
                    users(call.store).add(user)
                    users(call.store).key(user)
                end
                self.class.meanwhile&.call(name)
                report({ key: }) { key }
            end
        end

        def gone(call, name)
            taken_back(call, name, command: "program remove") do |user|
                users(call.store).remove(user)
            end
        end

        def changed(change, store)
            super
            return unless self.class.failing.include?(change.command)
            store.after_commit { raise "the notice" }
        end
    end

    def setup
        super
        Programs.failing = []
        Programs.meanwhile = nil
    end

    private

    def program = cli("program", "add", "backup", klass: Programs)

    def closed(*, klass: AppUsers) = command(klass, Closed.new).run([*])

    def command(klass, output)
        made = klass.new(store: @store, program: "app user", out: output,
                         err: @err = StringIO.new)
        made.mailbox = @sent
        made.told = @told
        made.known = @known
        made
    end
end
