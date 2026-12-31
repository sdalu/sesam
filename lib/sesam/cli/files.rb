# frozen_string_literal: true

require "etc"

module Sesam
    class CLI
        # A JSON store's file, kept the application's: a command run by
        # another account would leave a document, or its lock, that the
        # application may no longer open. Refused before anything is
        # read, since a read makes the lock.
        module Files
            private

            # Refused for `command` on a JsonStore this account must not
            # open, or that is not there to read. Another store's files
            # are its database's.
            def kept_by!(store, command)
                return unless store.is_a?(JsonStore)
                document!(store) if command.reads
                path = store.path
                return shared!(path) if File.exist?(path)
                made_by!(File.dirname(path))
            end

            # Refused where `store` is a JsonStore whose document is not
            # there: for a command that has nothing to do without one.
            def document!(store)
                return unless store.is_a?(JsonStore)
                return if File.exist?(store.path)
                raise Error, "#{store.path}: no such document"
            end

            # root writes for any owner (JsonStore keeps the document's);
            # another account, only where the document's group may write
            # and is both its own and its owner's: a rewrite gives the
            # document to whoever made it.
            def shared!(path)
                kept = File.stat(path)
                return if kept.uid == Process.euid || Process.euid.zero?
                return if kept.mode.allbits?(0o060) && kept.grpowned? &&
                          member?(kept.uid, kept.gid)
                name = account(kept.uid)
                raise Error, "#{path} is #{name}'s: run this as #{name}, or " \
                             "the application may not open what it leaves"
            end

            # The directory a first document is made in: made by any
            # other than its owner, root too, the document would be
            # theirs. Whether the application runs as that owner, sesam
            # cannot know.
            def made_by!(directory)
                owner = File.stat(directory).uid
                return if owner == Process.euid
                name = account(owner)
                raise Error, "there is no document yet, and #{directory} is " \
                             "#{name}'s: make it the application's " \
                             "account's, and run this as that account"
            end

            def member?(uid, gid)
                user = Etc.getpwuid(uid)
                user.gid == gid || Etc.getgrgid(gid).mem.include?(user.name)
            rescue ArgumentError
                false
            end

            def account(uid)
                Etc.getpwuid(uid).name
            rescue ArgumentError
                "account #{uid}"
            end
        end
    end
end
