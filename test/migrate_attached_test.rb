# frozen_string_literal: true

require "migrate_support"

# What an application put on sesam's tables, its triggers and its
# indexes, is there after a migration on SQLite, where a step has a
# table made anew (steps 3, 4 and 8): each by the SQL that made it.
class MigrateAttachedTest < Minitest::Test
    include MigrateSupport

    LOGGED = "BEGIN INSERT INTO log VALUES (NEW.id); END"

    ATTACHED = {
        trigger: "CREATE TRIGGER mine AFTER INSERT ON passkeys #{LOGGED}",
        trigger_in_another_case:
            "CREATE TRIGGER \"it's \"\"mine\"\"\" AFTER INSERT ON PassKeys " \
            "#{LOGGED}",
        partial: "CREATE INDEX mine ON passkeys (label) " \
                 "WHERE label IS NOT NULL",
        unique_partial: "CREATE UNIQUE INDEX mine ON passkeys (user) " \
                        "WHERE label = 'main'",
        expression: "CREATE INDEX mine ON passkeys (user, lower(label))",
        collated: "CREATE UNIQUE INDEX \"my \"\"own\"\"\" " \
                  "ON passkeys (label COLLATE NOCASE DESC)",
        plain: "CREATE INDEX mine ON passkeys(user,label)",
        expression_on_users: "CREATE INDEX mine ON users (length(name))",
        moment: "CREATE INDEX mine ON users (created_at, name)"
    }.freeze

    ATTACHED.each do |name, sql|
        [2, 7].each do |version|
            define_method(:"test_#{name}_is_kept_from_#{version}") do
                db = attached(version, sql)
                Sesam.migrate(db)
                assert_includes made(db), sql
            end
        end
    end

    def test_they_still_do_what_they_did
        db = attached(2, *ATTACHED.values_at(:trigger, :unique_partial)
                                  .zip(%w[mine other])
                                  .map { |sql, name| sql.sub("mine", name) })
        Sesam.migrate(db)
        passkey(db, "p1", "main")
        assert_equal ["p1"], db[:log].select_map(:said)
        assert_raises(Sequel::UniqueConstraintViolation) do
            passkey(db, "p2", "main")
        end
    end

    # Only the application's: what a step of sesam's drops stays so.
    def test_an_index_sesam_drops_does_not_come_back
        db = attached(8, "CREATE INDEX mine ON invites (lower(user))")
        assert_includes db[:sqlite_master].select_map(:name),
                        "invites_user_index"
        Sesam.migrate(db)
        names = db[:sqlite_master].where(tbl_name: "invites").select_map(:name)
        assert_includes names, "mine"
        refute_includes names, "invites_user_index"
    end

    # Step 10's: an index on a column dropped goes with it, and nothing
    # else of the table's.
    def test_an_index_on_a_moment_dropped_goes_alone
        kept = ["CREATE TRIGGER mine AFTER INSERT ON users " \
                "BEGIN INSERT INTO log VALUES (NEW.name); END",
                "CREATE INDEX part ON users (name) WHERE password IS NULL"]
        db = attached(9, "CREATE INDEX gone ON users (sessions_since)", *kept)
        Sesam.migrate(db)
        assert_empty kept - made(db)
        refute_includes db[:sqlite_master].select_map(:name), "gone"
    end

    def test_a_trigger_naming_a_moment_dropped_stops_it
        db = attached(9, "CREATE INDEX gone ON users (sessions_since)",
                      "CREATE TRIGGER mine AFTER INSERT ON users BEGIN " \
                      "INSERT INTO log VALUES (NEW.sessions_since); END")
        was = held(db)
        assert_raises(Sesam::Error) { Sesam.migrate(db) }
        assert_equal was, held(db)
    end

    # SQLite drops a column under a trigger that writes it, which would
    # refuse every write firing it after: on sesam's tables or not.
    def test_a_trigger_writing_a_moment_dropped_stops_it
        ["AFTER UPDATE OF password ON users BEGIN UPDATE users " \
         "SET sessions_since = 1 WHERE name = NEW.name; END",
         "AFTER INSERT ON log BEGIN UPDATE users " \
         "SET \"Given_Since\" = 1; END"].each do |body|
            db = attached(9, "CREATE TRIGGER mine #{body}")
            was = held(db)
            error = assert_raises(Sesam::Error) { Sesam.migrate(db) }
            assert_match(/trigger.*mine/, error.message)
            assert_equal was, held(db)
        end
    end

    private

    # A database at `version`, `sql` run in it.
    def attached(version, *sql)
        db = at(version)
        db.run("CREATE TABLE log (said TEXT)")
        sql.each { db.run(it) }
        db
    end

    def made(db) = db[:sqlite_master].select_map(:sql)

    def passkey(db, id, label)
        db[:users].insert_conflict.insert(name: "alice", name_key: "alice",
                                          created_at: 0)
        db[:passkeys].insert(id:, user: "alice", public_key: "pk", label:,
                             created_at: 0)
    end
end
