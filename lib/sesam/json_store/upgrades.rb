# frozen_string_literal: true

module Sesam
    class JsonStore
        # How a document of an older format than Disk::FORMAT becomes
        # this sesam's, one format at a time.
        module Upgrades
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
            # generations alone (migration 10); 7 to 8, an invitation
            # says whether recovery issued it, none before (migration
            # 11); 8 to 9, every open invitation not marked as
            # recovery's withdrawn (migration 14); 9 to 10, a document
            # holding a name no user could be given now refused, left
            # as it was (Users.misnamed!, migration 15); 10 to 11, a user
            # says since when they are locked, none before (migration
            # 16); 11 to 12, a table of the sessions users hold, none yet
            # (migration 17); 12 to 13, a passkey says when it was last
            # used, none before (migration 18).
            STEPS = {
                1 => lambda do |doc|
                    rows = doc[:passkeys]
                    return unless Disk.table?(rows)
                    rows.each { it[:label] = nil if it[:label] == "unnamed" }
                end,
                2 => lambda do |doc|
                    rows = doc[:users]
                    return unless Disk.table?(rows)
                    rows.each { it[:given_since] ||= 0 }
                end,
                3 => lambda do |doc|
                    rows = doc[:passkeys]
                    return unless Disk.table?(rows)
                    rows.each do |row|
                        row[:discoverable] = true unless row.key?(:discoverable)
                    end
                end,
                4 => ->(doc) { doc[:totps] ||= [] },
                5 => ->(doc) { Keys.upgrade!(doc) },
                6 => lambda do |doc|
                    rows = doc[:users]
                    return unless Disk.table?(rows)
                    rows.each do |row|
                        row.delete(:sessions_since)
                        row.delete(:given_since)
                    end
                end,
                7 => lambda do |doc|
                    rows = doc[:invites]
                    return unless Disk.table?(rows)
                    rows.each { it[:recovery] ||= false }
                end,
                8 => lambda do |doc|
                    rows = doc[:invites]
                    return unless Disk.table?(rows)
                    now = Stamp.ms(Time.now)
                    rows.reject! do |row|
                        !row[:recovery] && row[:used_at].nil? &&
                            row[:expires_at].to_i > now
                    end
                end,
                9 => lambda do |doc|
                    rows = doc[:users]
                    Users.misnamed!(rows.map { it[:name] }) if Disk.table?(rows)
                end,
                10 => lambda do |doc|
                    rows = doc[:users]
                    return unless Disk.table?(rows)
                    rows.each { it[:locked_at] ||= nil }
                end,
                11 => ->(doc) { doc[:user_sessions] ||= [] },
                12 => lambda do |doc|
                    rows = doc[:passkeys]
                    return unless Disk.table?(rows)
                    rows.each { it[:used_at] ||= nil }
                end
            }.freeze

            # `doc` at Disk::FORMAT, each upgrade from its own on applied in
            # turn; a format with none (0, a negative) is left as it is,
            # for Disk.shaped? to refuse.
            def self.upgraded(doc)
                while STEPS.key?(doc[:sesam])
                    STEPS.fetch(doc[:sesam]).call(doc)
                    doc[:sesam] += 1
                end
                doc
            end
        end
    end
end
