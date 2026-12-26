# frozen_string_literal: true

require "json"

require "sesam/store"
require "sesam/json_store/keys"

module Sesam
    class JsonStore
        # The document on disk: read and checked, written whole.
        module Disk
            # The document format this sesam reads and writes.
            FORMAT = 7

            # How a document of an older format becomes the next one,
            # written back at the read that upgrades it, so that the
            # upgrade happens once, as a database is migrated: 1 to 2,
            # a passkey with no label of its own holds none (nil), not
            # an English word; 2 to 3, a user holds the moment what was
            # given on their behalf was ended, 0 for none yet; 3 to 4, a
            # passkey says whether its authenticator stores it, which
            # every one before was asked to; 4 to 5, a table of TOTP
            # enrolments, none yet; 5 to 6, what migration 9 does to a
            # database (Keys.upgrade!); 6 to 7, a user holds no moment
            # their sessions or what was given ended by, their
            # generations alone (migration 10).
            UPGRADES = {
                1 => lambda do |doc|
                    rows = doc[:passkeys]
                    return unless table?(rows)
                    rows.each { it[:label] = nil if it[:label] == "unnamed" }
                end,
                2 => lambda do |doc|
                    rows = doc[:users]
                    return unless table?(rows)
                    rows.each { it[:given_since] ||= 0 }
                end,
                3 => lambda do |doc|
                    rows = doc[:passkeys]
                    return unless table?(rows)
                    rows.each do |row|
                        row[:discoverable] = true unless row.key?(:discoverable)
                    end
                end,
                4 => ->(doc) { doc[:totps] ||= [] },
                5 => ->(doc) { Keys.upgrade!(doc) },
                6 => lambda do |doc|
                    rows = doc[:users]
                    return unless table?(rows)
                    rows.each do |row|
                        row.delete(:sessions_since)
                        row.delete(:given_since)
                    end
                end
            }.freeze

            # The document at `path`, at this sesam's format, empty
            # tables for an absent file; TooNew past this sesam's format,
            # Error for what is not a document of this shape. One of an
            # older format is written back upgraded at once: an upgrade
            # draws random values (Keys.upgrade!), which a second draw
            # would change under what was issued from the first.
            def self.read(path)
                return empty unless File.exist?(path)
                doc = JSON.parse(File.read(path), symbolize_names: true)
                versioned!(path, doc)
                was = doc[:sesam]
                upgraded(doc).tap do |current|
                    shaped!(path, current)
                    write(path, current) unless was == FORMAT
                end
            rescue JSON::ParserError
                raise Error, "#{path} is not a JSON document"
            end

            def self.empty
                { sesam: FORMAT, ids: JsonStore::IDS.to_h { [it, 0] },
                  **JsonStore::TABLES.to_h { [it, []] } }
            end

            # A Hash saying its format, one this sesam knows.
            def self.versioned!(path, doc)
                unless doc.is_a?(Hash) && doc[:sesam].is_a?(Integer)
                    raise Error, "#{path} is not a sesam document"
                end
                return unless doc[:sesam] > FORMAT
                raise TooNew, "#{path} is at format " \
                              "#{doc[:sesam]}, this sesam knows " \
                              "up to #{FORMAT}: update it"
            end

            def self.shaped!(path, doc)
                return if shaped?(doc)
                raise Error, "#{path} is not a sesam document"
            end

            # `doc` at FORMAT, each upgrade from its own on applied in
            # turn; a format with none (0, a negative) is left as it is,
            # for #shaped? to refuse.
            def self.upgraded(doc)
                while UPGRADES.key?(doc[:sesam])
                    UPGRADES.fetch(doc[:sesam]).call(doc)
                    doc[:sesam] += 1
                end
                doc
            end

            def self.shaped?(doc)
                doc[:sesam] == FORMAT && doc[:ids].is_a?(Hash) &&
                    JsonStore::IDS.all? { doc[:ids][it].is_a?(Integer) } &&
                    JsonStore::TABLES.all? { table?(doc[it]) }
            end

            def self.table?(rows) = rows.is_a?(Array) && rows.all?(Hash)

            # A temp file beside the document, fsynced and renamed over
            # it, then the directory fsynced: an interrupted write leaves
            # the old document whole. A rewrite keeps the file's mode, a
            # new one is 0600.
            def self.write(path, doc)
                text = generated(path, doc)
                tmp = "#{path}.#{Process.pid}.#{rand(1 << 32)}.tmp"
                save(tmp, text, File.exist?(path) ? File.stat(path) : nil)
                File.rename(tmp, path)
                File.open(File.dirname(path), &:fsync)
            ensure
                File.unlink(tmp) if tmp && File.exist?(tmp)
            end

            # The document as text; Error for what JSON cannot hold (text
            # not UTF-8), before anything is written.
            def self.generated(path, doc)
                "#{JSON.pretty_generate(doc)}\n"
            rescue JSON::GeneratorError => e
                raise Error, "#{path}: not written, #{e.message}"
            end

            # The old file's mode, and its owner where the writer may
            # give it (root running a tool on the application's file,
            # which would otherwise be left to root alone).
            def self.save(tmp, text, old)
                mode = old ? old.mode & 0o7777 : 0o600
                flags = File::WRONLY | File::CREAT | File::EXCL
                File.open(tmp, flags, mode) do |file|
                    file.chmod(mode)
                    file.chown(old.uid, old.gid) if old && Process.euid.zero?
                    file.write(text)
                    file.fsync
                end
            end
        end
    end
end
