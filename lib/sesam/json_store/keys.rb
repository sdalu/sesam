# frozen_string_literal: true

require "sesam/store"

module Sesam
    class JsonStore
        # The keys a document's tables hold (Store::KEYS), checked on the
        # table as a write would leave it, under the store's lock: what
        # a database's unique indexes are to SequelStore.
        module Keys
            # Conflict where `rows`, a table as it would be, hold a key
            # twice; a nil among a key's values holds none, as in SQL.
            def self.check!(table, rows)
                Store::KEYS.fetch(table, []).each do |key|
                    held = rows.map { it.values_at(*key) }
                               .reject { it.include?(nil) }
                    next if held.uniq.size == held.size
                    raise Conflict, "#{table}: #{key.join(", ")} taken"
                end
            end

            # A document of format 5 holding its keys, as migration 9
            # makes a database: a table of spent values; each user the
            # lower-case key of their name and three generations, each
            # enrolment an id (Store.random_id); one invitation per user,
            # of several the newest open, else the newest. Error for two
            # names differing by case alone,
            # which nothing here can choose between.
            def self.upgrade!(doc)
                doc[:spent] ||= []
                users!(doc[:users]) if Disk.table?(doc[:users])
                doc[:totps]&.each { it[:id] ||= Store.random_id }
                invites = doc[:invites]
                doc[:invites] = newest(invites) if Disk.table?(invites)
            end

            def self.users!(rows)
                doubled = rows.map { it[:name].to_s }.group_by(&:downcase)
                              .values.select { it.size > 1 }.flatten
                unless doubled.empty?
                    raise Error, "users whose names differ by case " \
                                 "alone: #{doubled.sort.join(", ")}; " \
                                 "rename one"
                end
                rows.each { generations!(it) }
            end

            def self.generations!(row)
                row[:name_key] = row[:name].to_s.downcase
                %i[sessions_gen given_gen ways_gen].each do |gen|
                    row[gen] ||= Store.random_id
                end
            end

            # Of each user's invitations, the newest open one, else the
            # newest.
            def self.newest(rows)
                now = Stamp.ms(Time.now)
                rows.group_by { it[:user] }.values.map do |held|
                    open = held.select do |row|
                        row[:used_at].nil? && row[:expires_at].to_i > now
                    end
                    (open.empty? ? held : open).max_by { it[:id].to_i }
                end
            end
        end
    end
end
