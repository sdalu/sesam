# frozen_string_literal: true

require "json"

require "sesam/store"
require "sesam/json_store/keys"
require "sesam/json_store/upgrades"

module Sesam
    class JsonStore
        # The document on disk: read and checked, written whole.
        module Disk
            # The document format this sesam reads and writes.
            FORMAT = 12

            # The document at `path`, at this sesam's format, empty
            # tables for an absent file; TooNew past this sesam's format,
            # Error for what is not a document of this shape. One of an
            # older format is written back upgraded at once: an upgrade
            # draws random values (Keys.upgrade!), which a second draw
            # would change under what was issued from the first. Read as
            # bytes, which JSON takes for the UTF-8 they are: read as
            # text, they would be taken in the process's locale.
            def self.read(path)
                return empty unless File.exist?(path)
                doc = JSON.parse(File.binread(path), symbolize_names: true)
                versioned!(path, doc)
                was = doc[:sesam]
                Upgrades.upgraded(doc).tap do |current|
                    shaped!(path, current)
                    write(path, current) unless was == FORMAT
                end
            rescue JSON::ParserError
                raise Error, "#{path} is not a JSON document"
            end

            def self.empty
                { sesam: FORMAT, ids: JsonStore::IDS.to_h { [it, 0] },
                  **Store::TABLES.to_h { [it, []] } }
            end

            # A Hash saying its format, one this sesam knows, its tables
            # some (.tables!).
            def self.versioned!(path, doc)
                unless doc.is_a?(Hash) && doc[:sesam].is_a?(Integer)
                    raise Error, "#{path} is not a sesam document"
                end
                return tables!(path, doc) unless doc[:sesam] > FORMAT
                raise TooNew, "#{path} is at format " \
                              "#{doc[:sesam]}, this sesam knows " \
                              "up to #{FORMAT}: update it"
            end

            # Error where what a document of an older format holds as one
            # of the tables is none, before an upgrade reads its rows; a
            # table it lacks may be one a later format brought.
            def self.tables!(path, doc)
                bad = Store::TABLES.find { !doc[it].nil? && !table?(doc[it]) }
                raise Error, "#{path}: #{bad} is no table" if bad
            end

            def self.shaped!(path, doc)
                return if shaped?(doc)
                raise Error, "#{path} is not a sesam document"
            end

            def self.shaped?(doc)
                doc[:sesam] == FORMAT && doc[:ids].is_a?(Hash) &&
                    JsonStore::IDS.all? { doc[:ids][it].is_a?(Integer) } &&
                    Store::TABLES.all? { table?(doc[it]) }
            end

            def self.table?(rows) = rows.is_a?(Array) && rows.all?(Hash)

            # A temp file beside the document, fsynced and renamed over
            # it, then the directory fsynced: an interrupted write leaves
            # the old document whole. A rewrite keeps the file's mode and
            # group (.given), a new one is 0600.
            def self.write(path, doc)
                text = generated(path, doc)
                tmp = "#{path}.#{Process.pid}.#{rand(1 << 32)}.tmp"
                save(tmp, text, File.exist?(path) ? File.stat(path) : nil)
                File.rename(tmp, path)
                synced(File.dirname(path))
            ensure
                File.unlink(tmp) if tmp && File.exist?(tmp)
            end

            # The directory's fsync is a durability hint, asked once the
            # rename has landed: the new document is already the one
            # read, so a directory refusing it (opened, or synced) must
            # not report the write lost.
            def self.synced(dir)
                File.open(dir, &:fsync)
            rescue SystemCallError, IOError
                nil
            end

            # The document as text; Error for what JSON cannot hold (text
            # not UTF-8), before anything is written.
            def self.generated(path, doc)
                "#{JSON.pretty_generate(doc)}\n"
            rescue JSON::GeneratorError => e
                raise Error, "#{path}: not written, #{e.message}"
            end

            # `text` in a new file at `tmp`, with the access of the file
            # it replaces. Its bytes, UTF-8, whatever encodings the
            # process defaults to.
            def self.save(tmp, text, old)
                flags = File::WRONLY | File::CREAT | File::EXCL
                File.open(tmp, flags, 0o600) do |file|
                    given(file, old)
                    file.binmode.write(text)
                    file.fsync
                end
            end

            # `file`, made 0600, given the access of `old` (a File::Stat),
            # whatever the umask: its owner where root writes (running a
            # tool on the application's file, which would otherwise be
            # left to root alone), its group, then its mode, so that no
            # other group reads it meanwhile; 0600 for no `old`.
            def self.given(file, old, least: 0)
                return file.chmod(0o600) unless old
                mode = (old.mode & 0o7777) | least
                file.chown(old.uid, old.gid) if Process.euid.zero?
                file.chmod(grouped?(file, old.gid) ? mode : mode & ~0o2070)
            end

            # Whether `file` is of the group `gid`, given it where it is
            # not: a new file takes its directory's group, or the
            # writer's. false where the writer, not a member of it, may
            # not: its group's bits are then another's, who is given none.
            def self.grouped?(file, gid)
                file.chown(nil, gid) unless file.stat.gid == gid
                true
            rescue SystemCallError
                false
            end
        end
    end
end
