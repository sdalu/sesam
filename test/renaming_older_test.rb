# frozen_string_literal: true

require "migrate_support"
require "renaming_sample"

# A database Sesam.migrate refuses for its names, the user renamed by
# docs/users.md's sample, less what the guide says to leave out below
# its version, through SequelStore as it is; then it migrates.
class RenamingOlderTest < Minitest::Test
    include MigrateSupport

    # Before the totps, and the last before name_key and the
    # generations: two names differing by case alone are met below 9.
    [2, 8].each do |version|
        define_method(:"test_a_doubled_name_is_renamed_at_#{version}") do
            db = refused(version, %w[Bob bob], /case alone: Bob, bob/)
            renamed(db, version, "bob", "bobby")
            assert_migrated(db, %w[Bob bobby])
        end

        define_method(:"test_a_name_no_user_has_is_renamed_at_#{version}") do
            db = refused(version, ["Bob", "bob "], /no user's name: "bob "/)
            renamed(db, version, "bob ", "bobby")
            assert_migrated(db, %w[Bob bobby])
        end
    end

    private

    # The sample, as `version` takes it, run on `db`.
    def renamed(db, version, from, to)
        running = Object.new
        running.instance_eval(RenamingSample.at(version), "docs/users.md")
        running.rename(Sesam::SequelStore.new(db), from, to)
    end

    # A database at `version` holding `names`, the second with a key, an
    # invitation, and a passkey and an app bound to the name, which a
    # migration refuses.
    def refused(version, names, message)
        db = at(version)
        now = version < 3 ? Time.now : Sesam::Stamp.ms(Time.now)
        given = version < 3 ? {} : { sessions_since: 0 }
        names.each { db[:users].insert(name: it, created_at: now, **given) }
        owned(db, names.last, now)
        error = assert_raises(Sesam::Error) { Sesam.migrate(db) }
        assert_match message, error.message
        db
    end

    def owned(db, user, created_at)
        db[:user_keys].insert(user:, digest: "k", created_at:)
        db[:user_addresses].insert(user:, address: "192.0.2.7", created_at:)
        db[:invites].insert(user:, digest: "i", created_at:,
                            expires_at: created_at)
        db[:passkeys].insert(id: "p", user:, public_key: "pk", label: "phone",
                             created_at:)
        return unless db.table_exists?(:totps)
        db[:totps].insert(user:, secret: "sealed", created_at:)
    end

    # What was the second name's is the new one's, less what is bound to
    # a name.
    def assert_migrated(db, names)
        Sesam.migrate(db)
        assert_user(db, names)
        %i[user_keys user_addresses invites].each do |table|
            assert_equal [names.last], db[table].select_map(:user), table
        end
        assert_equal [0, 0], [db[:passkeys].count, db[:totps].count]
    end

    # Found by the key of the name, the generations filled.
    def assert_user(db, names)
        users = Sesam::Users.new(Sesam::SequelStore.new(db))
        assert_equal names, users.names
        assert_equal names.last, users.named(names.last.upcase)
        assert users.gens(names.last).to_h.values.all?, "no generation"
    end
end
