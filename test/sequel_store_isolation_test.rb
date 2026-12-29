# frozen_string_literal: true

require "test_helper"
require "sesam/sequel"

# The level a SequelStore's transaction asks of MySQL, read off a mock,
# no server being at hand: READ COMMITTED, PostgreSQL's own, under which
# two deleting then inserting beside each other do not deadlock.
class SequelStoreIsolationTest < Minitest::Test
    LEVEL = /ISOLATION LEVEL/

    def test_mysql_is_asked_to_read_what_is_committed
        said = begun(:mysql)
        assert_equal ["SET TRANSACTION ISOLATION LEVEL READ COMMITTED"],
                     said.grep(LEVEL)
        assert_operator said.index { LEVEL.match?(it) }, :<,
                        said.index("BEGIN")
    end

    def test_postgresql_is_asked_nothing
        assert_empty begun(:postgres).grep(LEVEL)
    end

    private

    # What a transaction of the store's sends a database of `type`.
    def begun(type)
        db = Sequel.mock(host: type)
        db.sqls
        Sesam::SequelStore.new(db).transaction { :done }
        db.sqls
    end
end
