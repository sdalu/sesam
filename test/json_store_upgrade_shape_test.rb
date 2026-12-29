# frozen_string_literal: true

require "json"

require "json_store_support"

# A document of an older format whose tables are none is refused by
# name, before an upgrade reads a row of it, and left as it was.
class JsonStoreUpgradeShapeTest < Minitest::Test
    include JsonStoreSupport

    def test_a_table_that_is_none_is_refused_left_as_it_was
        (1..9).to_a.product(Sesam::Store::TABLES - [:spent],
                            ["text", [nil], { a: 1 }]) do |format, table, bad|
            written = JSON.generate(document(format).merge(table => bad))
            File.write(@path, written)
            error = assert_raises(Sesam::Error, "#{format} #{table} #{bad}") do
                Sesam::JsonStore.new(@path).count(:users)
            end
            assert_includes error.message, @path
            assert_equal written, File.read(@path)
        end
    end

    private

    # An older document, each table there empty but those later formats
    # brought.
    def document(format)
        tables = Sesam::Store::TABLES - [:spent]
        tables -= [:totps] if format < 5
        { sesam: format, ids: { user_keys: 0, invites: 0 },
          **tables.to_h { [it, []] } }
    end
end
