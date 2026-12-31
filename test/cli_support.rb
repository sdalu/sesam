# frozen_string_literal: true

require "json"
require "stringio"

require "test_helper"
require "sesam/cli"
require "sesam/passkey"

# An application's command (AppUsers) run on a store of the test's,
# holding alice with a password: what it printed, on each stream, and
# its exit status.
module CLISupport
    PASSWORD = "a long enough password"

    # The least an application says; what it mailed, and the changes it
    # was told, kept by the test (@sent, @told).
    class AppUsers < Sesam::CLI
        attr_accessor :mailbox, :told, :known

        private

        def link(token, _options) = "https://app.example.org/invite##{token}"

        def deliver(invitation, _store)
            to = known[invitation.name] or return
            mailbox << [to, invitation]
            to
        end

        def changed(change, store) = told << [change, store.in_transaction?]
        def details(name, _store) = { email: known[name] }
    end

    def setup
        @store = TestStore.fresh
        @users = Sesam::Users.new(@store)
        @users.add("alice")
        @users.password!("alice", PASSWORD)
        @sent = []
        @told = []
        @known = {}
    end

    private

    # `words` run by `klass`; its status, @out and @err what it printed.
    def cli(*words, klass: AppUsers, input: "", store: @store, **)
        @out, @err = Array.new(2) { StringIO.new }
        command = klass.new(store:, program: "app user", out: @out,
                            err: @err, input: StringIO.new(input), **)
        { mailbox: @sent, told: @told, known: @known }.each do |name, value|
            command.public_send("#{name}=", value) if
                command.respond_to?("#{name}=")
        end
        command.run(words).tap { [@out, @err].each(&:rewind) }
    end

    def out = @out.string
    def err = @err.string
    def json = JSON.parse(out)

    # The changes told: [their words, whose, what they were made to].
    def changes = @told.map { |change, _| [change.command, change.user] }

    # The token of the link printed.
    def token = out[/#(\S+)/, 1]
end
