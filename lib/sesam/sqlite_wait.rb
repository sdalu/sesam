# frozen_string_literal: true

module Sesam
    # How a connection to an SQLite file waits for another writer: letting
    # go of Ruby's lock between two tries. SQLite's own wait, which Sequel
    # sets, holds it throughout: a thread of this process holding the
    # write lock could then not go on to its commit, every other thread
    # stood still with it, and the one waiting was refused at the end
    # ("database is locked").
    module SqliteWait
        # The least sqlite3 gem taken: before it, an interrupt (an
        # event's timeout, Outbox) reaching a thread in this wait leaves
        # the connection blocking every other thread for good.
        LEAST = "2.10.2"

        # Every connection of the database's to come, and whether those
        # open were all reached (.on).
        module Connecting
            attr_accessor :sesam_waits

            def connect(server)
                super.tap { SqliteWait.set(it, server_opts(server)) }
            end
        end

        # `db`'s connections waiting so, those open and those to come, as
        # long as its `timeout:` says. One frozen takes only those open:
        # it is given to Sesam.migrate or SequelStore.new before. One
        # another thread holds meanwhile is not reached: the next call
        # tries again until all were. Nothing to do for another database,
        # or another driver than sqlite3's.
        def self.on(db)
            return unless db.adapter_scheme == :sqlite
            return if to_come?(db) && db.sesam_waits
            least!
            db.extend(Connecting) unless to_come?(db) || db.frozen?
            all = reached(db) >= opened(db)
            db.sesam_waits = all unless db.frozen?
        end

        def self.to_come?(db) = db.singleton_class.include?(Connecting)

        # How many connections are open, those of each server.
        def self.opened(db)
            return db.pool.size unless db.sharded?
            db.pool.servers.sum { db.pool.size(it) }
        end

        # How many of the connections open were set.
        def self.reached(db)
            count = 0
            db.pool.all_connections do |connection|
                set(connection, db.opts)
                count += 1
            end
            count
        end
        private_class_method :to_come?, :opened, :reached

        def self.set(connection, opts)
            connection.busy_handler_timeout = Integer(opts[:timeout] || 5000)
        end

        def self.least!(version = ::SQLite3::VERSION)
            return unless Gem::Version.new(version) < Gem::Version.new(LEAST)
            raise Error, "an SQLite database needs sqlite3 #{LEAST} or " \
                         "later, not #{version}"
        end
    end
end
