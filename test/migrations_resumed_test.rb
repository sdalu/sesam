# frozen_string_literal: true

require "test_helper"

# A step whose DDL is there while the version is not, as a run stopped
# between the two leaves a database whose DDL no transaction undoes
# (MySQL): migrating again completes it, and ends as an unbroken run
# does. The DDL is written out here, as each step's own leaves it.
class MigrationsResumedTest < Minitest::Test
    DONE = {
        5 => lambda do |db|
            db.alter_table(:users) do
                add_column :given_since, :Bignum, null: false, default: 0
            end
        end,
        6 => lambda do |db|
            db.alter_table(:passkeys) do
                add_column :discoverable, TrueClass, null: false, default: true
            end
        end,
        7 => lambda do |db|
            db.create_table(:totps) do
                foreign_key :user, :users, type: String, primary_key: true,
                                           on_delete: :cascade
                String :secret, text: true, null: false
                Bignum :last_step, null: false, default: 0
                Bignum :created_at, null: false
            end
        end,
        9 => lambda do |db|
            db.create_table(:spent) do
                String :digest, primary_key: true
                Bignum :expires_at, null: false
            end
        end,
        16 => lambda do |db|
            db.alter_table(:users) { add_column :locked_at, :Bignum }
        end,
        18 => lambda do |db|
            db.alter_table(:passkeys) { add_column :used_at, :Bignum }
        end
    }.freeze

    DONE.each do |step, ddl|
        define_method(:"test_step_#{step}_done_but_unsaid_completes") do
            db = Sequel.sqlite
            Sequel::Migrator.run(db, Sesam::Schema::DIRECTORY,
                                 target: step - 1, table: Sesam::Schema::TABLE)
            ddl.call(db)
            Sesam.migrate(db)
            assert_equal unbroken, made(db)
        end
    end

    private

    def unbroken = made(Sequel.sqlite.tap { Sesam.migrate(it) })

    # What SQLite says it holds: each table and index, and its DDL.
    def made(db)
        db[:sqlite_master].exclude(sql: nil).order(:type, :name)
                          .select_map(%i[type name sql])
    end
end
