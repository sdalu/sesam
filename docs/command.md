# The command

Back to the [README](../README.md).

Users managed from the command line: added, invited, listed, removed,
and each of their ways in. sesam has the commands, the application the
rest (its store, its links, its mail), so it is a class the application
writes a small one below, run by a script or a command of its own.

## Setting it up

`bin/users`, for an application whose settings are made in `config.rb`:

```ruby
require "sesam/cli"

class AppUsers < Sesam::CLI
    private

    # The page that spends an invitation, the token after a "#".
    def link(token, _options)
        "https://app.example.org/welcome##{token}"
    end
end

exit AppUsers.new(store:).run(ARGV)
```

`sesam/cli` is loaded only where it is asked for: the web application
carries none of it. `store:` is a store, or a callable yielding one, as
`Sesam::Settings` takes it, and `reserved:` the names no user may take,
as given there. `program:` is what the usage calls the command (`app
users`), the script's own name unless said. `clock:` is what answers
`now`, the moment a user, an invitation or a key is made at: `Time`
unless said, one that stands still in a test.

## The commands

| Command | What it does |
| --- | --- |
| `add NAME` | a user, and their invitation |
| `invite NAME` | a new invitation, the open one withdrawn |
| `uninvite NAME` | their open invitation, withdrawn |
| `list` | each user, how they sign in |
| `show NAME` | one user whole |
| `remove NAME` | the user, and all that is theirs |
| `password NAME` | their password, typed; their sessions end |
| `signout NAME` | every session of theirs ended |
| `lock NAME` | kept out by every way in, what is theirs kept |
| `unlock NAME` | let in again |
| `key add NAME` | a new API key, shown once |
| `key list NAME` | their API keys |
| `key remove NAME ID` | one of them, gone |
| `passkey list NAME` | their passkeys and security keys, when last used |
| `passkey remove NAME ID` | one of them, gone |
| `app remove NAME` | their authenticator app, gone |
| `address add NAME IP` | a LAN address they are known at |
| `address remove NAME IP` | one of them, no longer |
| `address list [NAME]` | the LAN addresses known, and whose |
| `sessions sweep` | every user's lapsed sessions, gone from the store |

- `add` and `invite` take `--for 90m` (or `2h`, `1h30`, `3d`, `1w`,
  `1d12h`), a week unless told, a day for a user who has a way in
  already (`invite_for` says otherwise); and
  `--print`, the link printed and handed to no one.
- `list` leaves out a column no user has anything in; `--wide` shows
  every one, and what the application keeps for it (`wide_details`).
- `password` is typed twice, unseen, or read as a line of standard input
  with `--stdin`; `--remove` leaves none. `signout --passkeys` removes
  every passkey besides: for a device lost, before its user spends a new
  invitation, or the passkey registered with it goes too.
- `lock` keeps a user out until `unlock`, their password, passkeys and
  keys left as they are; their sessions and links end for good
  ([Locking a user](users.md#locking-a-user)).
- `sessions sweep` is for a daily job, where sessions are kept in the
  store (`own_sessions`, [Sessions](sessions.md)); elsewhere it finds
  none. It ends no session still open, and `changed` is not told.
- `--json`, anywhere, prints what a command answers as JSON. What the
  application adds of a user is under `details`, apart from sesam's.
  Errors stay text, unless the application says their JSON
  ([JSON of its own](#json-of-its-own)).
- `help`, and `help COMMAND` for its options.

No command takes a secret as an argument, which a shell's history and
`ps` keep. A link or a key that could not be printed (a pipe closed, a
disk full) is taken back. The exit status is 0 once done, 1 where the
command was refused or did not finish, 2 for a line not read, 130 where
interrupted. One that fails once its change is made says so: "the change
is kept, but was not printed: Broken pipe".

### A lost password, passkey or phone

| Lost | Commands |
| --- | --- |
| a password | `invite NAME` |
| a device in other hands | `lock NAME`; once settled, `unlock NAME` |
| an account in other hands | `lock NAME`, `password NAME`, `signout NAME --passkeys`, `app remove NAME`, `key list NAME` and `key remove NAME ID` for each; the address their links are mailed to put right in the application; then `unlock NAME` |
| a device holding a passkey | `passkey remove NAME ID`, then `signout NAME`; or `signout NAME --passkeys`; then `invite NAME` where it was their only way in |
| an authenticator app | `app remove NAME`, then `signout NAME`, and `invite NAME` where they are locked out |
| an API key | `key remove NAME ID`, then `key add NAME` |

`unlock` gives back every passkey, app and key left, one that someone else
added meanwhile too: remove those first. An address someone else put in
would be mailed the next recovery link.

`signout` ends the sessions open on the device lost, which the other
commands leave. An invitation spent does what the settings' policy says besides
([What a spent invitation
does](proxies.md#what-a-spent-invitation-does)).

## What the application says

Private methods of its class, `link` alone wanted (by `add` and
`invite`):

- `link(token, options)`: the link an invitation is. `options` are the
  command's.
- `deliver(invitation, store)`: hand it over (mail it), `invitation`
  saying its `name`, its `link` and when it `expires`; answer whom it
  went to (a String), `true`, or `nil` for a link to be printed. Any
  other answer, `false` or a mail's object among them, counts as a
  failure. It runs
  once the invitation is kept, no lock held while a mail server takes
  its time. What it raises withdraws the invitation, a user just added
  staying unless `undelivered` says otherwise.
- `undelivered`: what becomes of a user just added whose invitation
  reached no one (`deliver` failed, its link could not be printed):
  `:keep`, sesam's own answer, or `:remove`, which `changed` is told as
  `"remove"`. One whose invitation was spent or replaced meanwhile
  stays.
- `changed(change, store)`: called in the transaction of each change, so
  that an audit's row is kept with it or not at all. `change` says the
  `command` (`"key add"`), the `user` as kept, the `options` and `about`,
  what it was made to (`{ id: "3" }`), never a secret. What it raises,
  and `store.rollback!`, undo the change. An invitation or a key taken
  back is told too, as `"uninvite"` or `"key remove"`, with no options:
  go by the `command`. A notice waits for the change to be kept
  (`store.after_commit`): one that fails is said, the exit status 1, the
  change kept, but a link or a key not shown yet, which is taken back.
- `details(name, store)`: a Hash of what else is known of a user, a
  title each (a text, a number, a moment, a list): columns of `list`,
  lines of `show`.
- `wide_details(name, store)`: the same, for what would make `list` too
  wide: columns with `list --wide` alone, lines of `show` always, and in
  `--json` beside the others, under `details`. A plain `list` does not
  call it, so that it may cost more. A title `details` has too is shown
  as said here (the day in one, the moment in the other).
- `sections(name, store)`: a Hash of what `show` says below all else, a
  title each: an Array of Hashes, drawn as a table under their keys, or
  of texts, a line each. With `--json`, under `sections` as given.
- `invite_for(established)`: the seconds an invitation opens where
  `--for` does not say, `established` for a user who has a way in
  already.
- `refusals`: the exceptions of the application's said as one line, as
  sesam's are; any other is raised.
- `opened(command) { |store| }`: the store opened, where the application
  makes it then: `command.reads` says that nothing should be created.
- `view`: how text is drawn ([Colours and tables](#colours-and-tables)).
- `usage_notes`: lines the application adds below the usage, where it
  lists commands.
- `json(data)`: what a command answers, as `--json` prints it ([JSON of
  its own](#json-of-its-own)).
- `json_error(said, usage)`: what went wrong, as `--json` prints it.

## Commands and options of its own

On a `SequelStore`, whose `db` has the application's tables:

```ruby
class HouseUsers < AppUsers
    option "add", :email, "--email ADDRESS", "where they are mailed"
    command "log", "[NAME]", does: "what was changed", reads: true
    without "address"

    private

    # In the change's transaction: the address kept with its user, and
    # gone with them.
    def changed(change, store)
        emails = store.db[:emails]
        case change.command
        when "add"
            address = change.options[:email]
            emails.insert(user: change.user, address:) if address
        when "remove"
            emails.where(user: change.user).delete
        end
        store.db[:audit].insert(who: change.user, what: change.command)
    end

    def details(name, store)
        { email: store.db[:emails].where(user: name).get(:address) }
    end

    def log(call)
        rows = call.store.db[:audit].all
        rows = rows.select { it[:who] == call.name } if call.name
        report(rows) { |view| view.table(%w[who what], rows.map(&:values)) }
    end
end
```

- `command(words, operands, does:, options:, reads:)`, its `options` a
  Hash of what `OptionParser#on` takes by key, is performed by the
  method of its name (`key_add` for `"key add"`), given a Call: its
  `store`, `operands`, `options`, and `name`, the user's as kept where
  the first operand is `NAME`. One of sesam's may be declared anew, or
  its method written otherwise; `help` is the usage, never a command.
- `option(words, key, *spec)` adds one to a command, `spec` being what
  `OptionParser#on` takes, its key and its switch none the command has
  (`--json`, `--help` and `-h` are every command's);
  `without(*words)` leaves commands out.
- Its methods are written with what sesam's are ([Writing a
  command](#writing-a-command)).
- Any other method of sesam's is its own: a class, or a module it
  includes, defining one of that name is a `Sesam::CLI::Error` as the
  command is made.

## Writing a command

A user for a program, with a key and no invitation, shown once:

```ruby
class ProgramUsers < AppUsers
    command "program add", "LABEL", does: "a program's key, shown once"
    command "program remove", "NAME", does: "the program, and its key"

    private

    def program_add(call)
        label = call.operands.first
        name = "program-#{SecureRandom.hex(4)}"
        shown_or(-> { program_taken_back(call, name) }) do
            secret = change(call, name, label:) do |user|
                users(call.store).add(user)
                users(call.store).key(user, label:)
            end
            report({ user: name, key: secret }) do |view|
                ["#{name}'s key, shown this once:",
                 view.paint(secret, :secret)]
            end
        end
    end

    def program_taken_back(call, name)
        taken_back(call, name, command: "program remove") do |user|
            users(call.store).remove(user)
        end
    end

    def program_remove(call)
        unless call.name.start_with?("program-")
            raise Error, "#{call.name} is no program"
        end
        change(call) { |user| users(call.store).remove(user) }
        report({ removed: call.name }) { "#{call.name} removed" }
    end
end
```

- `call.operands` are the words given. The first is a user's, as kept,
  only where the command declares it `NAME`; `LABEL` is left as typed.
- `change(call, user, command:, options:, **about) { |user| ... }` makes a
  change and tells it (`changed`), in one transaction, and answers the
  block's value. `user` is `call.name`, `command` and `options` the
  call's, unless given; `about` is what `changed` reads in
  `change.about`: no secret there.
- `users(store)`, `passkeys(store)` and `totps(store)` are sesam's own
  calls ([The calls](users.md#the-calls)). One on a name no user has
  raises, and the command is refused; a change of the application's
  alone asks `users(call.store).found!(call.name)` first.
- `report(data) { |view| lines }` prints `data` as JSON with `--json`,
  the block's lines else. `view.paint`, `view.table`, `view.pairs` and
  `view.title` draw them.
- `shown_or(undo) { ... }` calls `undo` where the block, which makes a
  secret and shows it, is left before its end: one nobody was shown opens
  nothing. `taken_back(call, user, command:, **about) { |user| ... }` is
  that undoing: a change told with none of the call's options, made all
  the same where `changed` refuses to be told. It does nothing where this
  run kept no change to that user: a name that was taken is left to who
  has it. A command that fails says itself whether its change is kept,
  undone, or could not be undone. An `undo` that goes by neither
  `taken_back` nor `change` is not seen: the command then says to look at
  what is left.
- `Kept` and `Unsaid` are what `change` and `report` raise, both a
  `Sesam::CLI::Error` whose `why` says the reason alone: a change kept
  whose notice failed, and an answer not printed. Left alone, each is
  said in English. A command rescues them outside `shown_or`, its undoing
  run, to say its own words; it does not say what became of the change,
  which sesam adds where it is not undone.
- `raise Error, "why"` refuses, said in one line, exit status 1. Asking
  something of who runs it: print on `@err`, read from `@input`, and
  refuse where `@input.tty?` is false. Ask before the change, never in
  it.

## Colours and tables

Text is coloured on a terminal, never in a pipe, nor where `NO_COLOR` is
set or the terminal is a dumb one. sesam's commands say what a word is,
never a colour: `name`, `title`, `yes`, `none`, `waiting`, `secret`,
`error`. An application whose other commands draw otherwise answers a
View of its own:

```ruby
class HouseView < Sesam::CLI::View
    COLOURS = { name: 96, title: 1, yes: 32, none: 90, waiting: 33,
                secret: 95, error: 31 }.freeze

    def paint(text, style)
        return text.to_s unless color?
        "\e[#{COLOURS.fetch(style)}m#{text}\e[0m"
    end

    def usage(lines, out)
        on = HouseView.new(out)
        lines.map do |line|
            line.sub(/\AUsage:/) { on.paint(it, :title) }
        end
    end
end

class PaintedUsers < AppUsers
    private

    def view = @view ||= HouseView.new(@out)
end
```

- `table(header, rows)` answers the lines of a table, each cell a text or
  `[text, style]`: overridden, `list` is drawn with the application's own
  tables.
- `usage(lines, out)` answers the lines of a usage as `out` shows them,
  sesam's own as they are: for `help`, `out` is the output; for a line
  not read, standard error, which may be a terminal where the output is
  not (`@out` above), and the other way round. `json_error` is given the
  lines undrawn.
- `list` shows a column only where a user has something in it: no
  `locked since` where no one is locked, no `email` where no one gave
  one. `--wide` shows them all, and `--json` says every field of every
  user either way. `filled(header, rows)` leaves such columns out of a
  table of the application's own:
  `view.table(*view.filled(header, rows))`.
- `HouseView.new(@out, color: true)` colours whatever the output, for a
  command with an option saying so.
- What users wrote (a label, an address) has its control characters
  taken out before it is drawn, by sesam's `table` and `pairs`; an
  application drawing its own takes them out itself.

## JSON of its own

An application whose other commands print JSON of another form says it
once, for sesam's commands and its own:

```ruby
class JsonUsers < AppUsers
    private

    def json(data) = super({ format: 1, data: })

    def json_error(said, usage)
        JSON.generate({ error: said, usage: }.compact)
    end
end
```

- `json(data)` answers the text of what a command answers, its `data` a
  Hash or an Array of them; `super` writes moments in ISO 8601.
- `json_error(said, usage)` answers the text of what went wrong, on
  standard error. `usage` is the usage's lines for a line not read (exit
  status 2), `nil` for a command refused. `nil` answered, sesam's own
  answer, says it as text. An undoing that failed is said apart, by a
  second call.
- Neither is asked for the usage `help` prints, which is text always.

## A store in a file

A `JsonStore`'s document is the application's: written by another
account, it may be one the application can no longer open. The command is
refused, before it reads anything, to an account that is neither its
owner, nor root, nor of a group that may write the document, its owner's
too; and to any but the directory's owner, root among them, where there
is no document yet. A command that
only reads makes none, nor does `sessions sweep`: `list` on a mistyped
path is refused.

An SQLite database has no such guard: run the command as the
application's account.
