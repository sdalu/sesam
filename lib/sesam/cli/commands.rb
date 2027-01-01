# frozen_string_literal: true

module Sesam
    # sesam's own commands (CLI::Declared), each performed by the method
    # of its name (CLI::People, Invitations, Passwords, WaysIn, Sweeping).
    class CLI
        INVITED = {
            for: ["--for DURATION", "how long it opens (90m, 2h, 3d, 1w)"],
            print: ["--print", "its link printed, handed to no one"]
        }.freeze
        private_constant :INVITED

        command "add", "NAME", does: "a user, and their invitation",
                               options: INVITED
        command "invite", "NAME",
                does: "a new invitation, the open one withdrawn",
                options: INVITED
        command "uninvite", "NAME", does: "their open invitation, withdrawn"
        command "list",
                does: "each user, how they sign in", reads: true,
                options: { wide: ["--wide", "every column, empty or not"] }
        command "show", "NAME", does: "one user whole", reads: true
        command "remove", "NAME", does: "the user, and all that is theirs"
        command "password", "NAME",
                does: "their password, typed; their sessions end",
                options: {
                    stdin: ["--stdin", "read from standard input, a line"],
                    remove: ["--remove", "none any more"]
                }
        command "signout", "NAME",
                does: "every session of theirs ended",
                options: { passkeys: ["--passkeys", "and every passkey gone"] }
        command "lock", "NAME",
                does: "kept out by every way in, what is theirs kept"
        command "unlock", "NAME", does: "let in again"
        command "key add", "NAME",
                does: "a new API key, shown once",
                options: { label: ["--label TEXT", "what it is for"] }
        command "key list", "NAME", does: "their API keys", reads: true
        command "key remove", "NAME ID", does: "one of them, gone"
        command "passkey list", "NAME",
                does: "their passkeys and security keys, when last used",
                reads: true
        command "passkey remove", "NAME ID", does: "one of them, gone"
        command "app remove", "NAME", does: "their authenticator app, gone"
        command "address add", "NAME IP",
                does: "a LAN address they are known at"
        command "address remove", "NAME IP", does: "one of them, no longer"
        command "address list", "[NAME]",
                does: "the LAN addresses known, and whose", reads: true
        command "sessions sweep",
                does: "every user's lapsed sessions, gone from the store"
    end
end
