# frozen_string_literal: true

require "json_store_support"

# What JsonStore hands out and takes in are copies: a string of a row
# returned, or of a row given, changed afterwards never reaches the
# document, inside one transaction too (where the document is held).
class JsonStoreCopiesTest < Minitest::Test
    include JsonStoreSupport

    def test_a_returned_string_changed_reaches_nothing
        @store.insert(:users, { name: "alice", label: +"phone" })
        @store.transaction do
            @store.first(:users, name: "alice")[:label] << " lost"
            @store.all(:users).first[:label] << " lost"
            @store.update(:users, { rank: 1 }, name: "alice")
        end
        assert_equal "phone", @store.first(:users, name: "alice")[:label],
                     "a string returned and changed reached the document"
    end

    def test_a_string_inserted_then_changed_reaches_nothing
        label = +"phone"
        @store.transaction do
            @store.insert(:users, { name: "alice", label: })
            label << " lost"
            @store.update(:users, { rank: 1 }, name: "alice")
        end
        assert_equal "phone", @store.first(:users, name: "alice")[:label],
                     "a string inserted and changed reached the document"
    end

    def test_a_string_updated_then_changed_reaches_nothing
        @store.insert(:users, { name: "alice" })
        label = +"tablet"
        @store.transaction do
            @store.update(:users, { label: }, name: "alice")
            label << " lost"
            @store.update(:users, { rank: 1 }, name: "alice")
        end
        assert_equal "tablet", @store.first(:users, name: "alice")[:label],
                     "a string updated and changed reached the document"
    end
end
