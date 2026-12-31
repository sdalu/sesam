# frozen_string_literal: true

require "io/console"
require "optparse"

require "sesam"
require "sesam/cli/addresses"
require "sesam/cli/declared"
require "sesam/cli/files"
require "sesam/cli/handing"
require "sesam/cli/help"
require "sesam/cli/invitations"
require "sesam/cli/line"
require "sesam/cli/locking"
require "sesam/cli/passwords"
require "sesam/cli/people"
require "sesam/cli/sessions"
require "sesam/cli/telling"
require "sesam/cli/text"
require "sesam/cli/undoing"
require "sesam/cli/view"
require "sesam/cli/ways_in"

module Sesam
    # Who may use an application, from its command line: users added,
    # invited, listed and removed, and each of their ways in. A class of
    # the application's below this one says what sesam cannot know (the
    # link an invitation is, #link; who mails it, #deliver; what its
    # audit keeps of a change, #changed; what else it knows of a user,
    # #details), and may add commands and options of its own (Declared).
    # Loaded only where asked for: `require "sesam/cli"`.
    #
    #   exit AppUsers.new(store:).run(ARGV)
    #
    # A command answers data (a Hash, or an Array of them): printed as
    # JSON with --json, else as the text its block makes with the View,
    # which an application may replace to draw as the rest of its command
    # does (#view). A secret is taken from no argument, which a shell's
    # history and `ps` keep, and is in no Change.
    class CLI
        extend Declared
        include Addresses
        include Files
        include Handing
        include Help
        include Invitations
        include Line
        include Locking
        include People
        include Passwords
        include Sessions
        include Telling
        include Undoing
        include WaysIn

        # What a command refuses, said as one line.
        class Error < Sesam::Error; end

        # A change kept, and what the application does after it failed.
        class Kept < Error
            attr_reader :why

            def initialize(why)
                @why = why
                super("the change is kept, but what the application does " \
                      "after it failed: #{why}")
            end
        end

        # What was to reach someone and did not: an answer not printed, an
        # invitation not handed over.
        class Unsaid < Error
            def why = message
        end

        # A command line sesam cannot read, answered with the usage.
        class Usage < Error; end

        # A command as given: the store it works on, its operands (the
        # user's name first, where it takes one) and its options by key.
        Call = Data.define(:command, :store, :operands, :options) do
            def name = operands.first
        end

        # A change made, as #changed is told it: the command's words
        # ("key add"), the user as kept, the options given and what it
        # was made to (a key's id, an address); never a secret.
        Change = Data.define(:command, :user, :options, :about)

        # Where text goes and what is typed comes from.
        Streams = Data.define(:out, :err, :input) do
            def initialize(out: $stdout, err: $stderr, input: $stdin) = super
        end

        # The exit status of a command done, refused, not read, and
        # interrupted.
        DONE = 0
        REFUSED = 1
        MISUSED = 2
        INTERRUPTED = 130

        HELP = %w[help --help -h].freeze

        # What an application's class may define of sesam's, besides the
        # commands themselves.
        HOOKS = %i[initialize link deliver changed details wide_details
                   refusals view opened usage_notes json json_error
                   sections invite_for undelivered].freeze

        # store: a store, or a callable yielding one (as a Settings
        # takes it). reserved: the names no user may take. program: what
        # the usage calls this command, the running one unless said.
        # clock: what answers `now`, the moment each change is made at.
        # The rest are Streams' (out:, err:, input:).
        def initialize(store:, reserved: [], program: nil, clock: Time,
                       **streams)
            @store = store
            @reserved = reserved
            @program = program || File.basename($PROGRAM_NAME)
            @clock = clock
            self.class.own!
            given = Streams.new(**streams)
            @out = given.out
            @err = given.err
            @input = given.input
        end

        # The command `argv` says run; its exit status.
        def run(argv)
            begun
            answered(argv)
        rescue Interrupt
            @err.puts unless @json
            INTERRUPTED
        rescue Sesam::Error, SystemCallError, *database, *refusals => e
            complained(e)
        ensure
            left_said
        end

        private

        # What a database that does not answer raises (busy, not
        # migrated, read only), where Sequel is loaded.
        def database
            return [] unless defined?(::Sequel::DatabaseError)
            [::Sequel::DatabaseError, ::Sequel::PoolTimeout]
        end

        # What the application says of itself.

        # The link the invitation `token` is, on the application's page
        # that spends it, the token after a "#", which no server is sent.
        # options: the command's.
        def link(_token, _options)
            raise Error, "#{self.class} says no link: define link(token, " \
                         "options)"
        end

        # `invitation` (Invitation: name, link, expires) handed to its
        # user, once it is kept: what it was handed to (an address), or
        # true; nil where its link is to be printed. Any other answer, as
        # what it raises, withdraws the invitation.
        def deliver(_invitation, _store) = nil

        # What becomes of a user just added whose invitation reached no
        # one: kept (:keep), or removed with it (:remove).
        def undelivered = :keep

        # `change` (Change), in its transaction in `store`: an audit's
        # row, or what an option of the application's sets, kept with it
        # or not at all. What it raises, and store.rollback!, undo it.
        def changed(_change, _store) = nil

        # What else the application knows of the user `name`, by title:
        # columns of `list` and lines of `show`.
        def details(_name, _store) = {}

        # What else, too much for `list`: columns with --wide alone, and
        # lines of `show`. A title of `details` takes its place there.
        def wide_details(_name, _store) = {}

        # What else `show` says of the user `name`, by title, below their
        # keys and passkeys: rows (an Array of Hashes, drawn as a table)
        # or lines (an Array of texts).
        def sections(_name, _store) = {}

        # The seconds an invitation opens where --for does not say:
        # `established` for a user with a way in already, who asks for it
        # now; else a first one.
        def invite_for(established)
            established ? ESTABLISHED : Users::INVITE_FOR
        end

        # What the application's own commands and hooks refuse, said as
        # one line as sesam's own.
        def refusals = []

        # What the application adds below the usage: lines.
        def usage_notes = []

        # What a command answers, as --json prints it.
        def json(data) = JSON.pretty_generate(View.json(data))

        # What went wrong, as --json prints it on standard error, `usage`
        # the usage's lines for a line not read, nil else; nil for it to
        # be said as text.
        def json_error(_said, _usage) = nil

        # How text is drawn (View).
        def view = @view ||= View.new(@out)

        # The store given to the block for `command` (Command#reads): an
        # application that makes its store when it opens it makes none
        # for a command that reads.
        def opened(_command, &)
            return yield @store if Sesam.store?(@store)
            @store.call(&)
        end

        def users(store) = Users.new(store, reserved: @reserved)
        def passkeys(store) = Passkeys.new(store)
        def totps(store) = Totps.new(store)
    end
end

require "sesam/cli/commands"
