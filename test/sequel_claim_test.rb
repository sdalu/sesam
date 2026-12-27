# frozen_string_literal: true

require "test_helper"

# A claim is a plain INSERT on every database: its unique violation
# alone answers false, inside a savepoint so that an enclosing
# transaction goes on; any other error (a NOT NULL, a value too long)
# raises, where INSERT IGNORE (MySQL) would have stored a value cut or
# defaulted. MySQL and PostgreSQL are Sequel's mocks here: what they
# are sent, not a server.
class SequelClaimTest < Minitest::Test
    ROW = { id: "c1", user: "alice" }.freeze

    # A database of `host`'s dialect whose every INSERT raises
    # `raising` (MySQL's as an autoid, PostgreSQL's as a RETURNING).
    def mock(host, raising)
        refuse = ->(_sql) { raise raising, "refused" }
        Sequel.mock(host:, autoid: refuse, fetch: refuse)
    end

    def test_a_taken_key_answers_false_by_a_plain_insert
        %w[mysql postgres].each do |host|
            db = mock(host, Sequel::UniqueConstraintViolation)
            refute Sesam::SequelStore.new(db).claim(:passkeys, ROW)
            inserts = db.sqls.grep(/INSERT/)
            assert_equal 1, inserts.size
            refute_match(/IGNORE|ON CONFLICT/, inserts.first,
                         "#{host}: a claim is not a plain insert")
        end
    end

    def test_another_error_than_a_taken_key_raises
        %w[mysql postgres].each do |host|
            db = mock(host, Sequel::NotNullConstraintViolation)
            assert_raises(Sequel::NotNullConstraintViolation,
                          "#{host}: an error other than a taken key passed") do
                Sesam::SequelStore.new(db).claim(:passkeys, ROW)
            end
        end
    end

    def test_a_claim_refused_inside_a_transaction_is_its_savepoint_alone
        db = mock("postgres", Sequel::UniqueConstraintViolation)
        store = Sesam::SequelStore.new(db)
        store.transaction { store.claim(:passkeys, ROW) }
        sent = db.sqls
        assert_includes sent, "ROLLBACK TO SAVEPOINT autopoint_1",
                        "a refused claim was not undone by its savepoint"
        assert_equal "COMMIT", sent.last
    end

    def test_on_sqlite_a_taken_key_answers_false_and_the_row_stays
        db = Sequel.sqlite
        Sesam.migrate(db)
        store = Sesam::SequelStore.new(db)
        store.insert(:users, { name: "alice", created_at: 0 })
        kept = { **ROW, public_key: "pk", sign_count: 0, created_at: 0 }
        assert store.claim(:passkeys, kept)
        refute store.claim(:passkeys, { **kept, public_key: "other" })
        assert_equal ["pk"], db[:passkeys].select_map(:public_key)
    end
end
