# frozen_string_literal: true

require "test_helper"
require "sesam/web"

# docs/routes.md opens with a table of every route of sesam's route
# table (its verb, its path, whether it is open to all and what it
# does); this reads it back out of the Markdown and compares verb,
# path and openness with the Parts' ROUTES that Web::TABLE is made of.
class RoutesTableTest < Minitest::Test
    GUIDE = File.expand_path("../docs/routes.md", __dir__)
    ROW = /\A\| `(\w+)` \| `([^`]+)` \| (yes|no) \| (.+?) \|\z/

    Row = Data.define(:verb, :path, :open, :does)

    def table
        text = File.read(GUIDE)[/^## At a glance\n(.*?)^## /m, 1]
        refute_nil text, "no 'At a glance' part in docs/routes.md"
        text.lines.map(&:chomp).filter_map do |line|
            next unless line.start_with?("| `")
            row = ROW.match(line)
            refute_nil row, "a row the test cannot read: #{line}"
            Row.new(row[1], row[2], row[3] == "yes", row[4])
        end
    end

    def routes
        Sesam::Web::SETS.flat_map { it::ROUTES }.map do |route|
            [route.verb.to_s.upcase, route.path, route.open]
        end
    end

    def test_every_route_has_a_row_and_no_other_has
        listed = table.map { [it.verb, it.path, it.open] }
        assert_equal routes.sort, listed.sort
    end

    def test_no_route_is_listed_twice
        listed = table.map { [it.verb, it.path] }
        assert_equal listed.uniq, listed
    end

    def test_each_row_says_what_it_does
        table.each do |row|
            refute_empty row.does.strip, "#{row.verb} #{row.path}"
        end
    end

    def test_the_route_table_serves_each_row
        table.each do |row|
            path = row.path.sub(":id", "7")
            match = Sesam::Web.route(row.verb, path)
            refute_nil match, "#{row.verb} #{row.path}"
            assert_equal row.open, match.open
        end
    end
end
