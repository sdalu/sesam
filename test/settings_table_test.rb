# frozen_string_literal: true

require "test_helper"

# docs/settings.md is a table of every keyword of Sesam::Settings (its
# default, or "required", and the guide that describes it); this reads
# it back out of the Markdown and compares it with Settings::DEFAULTS
# and `store:`, and with the guides it links to.
class SettingsTableTest < Minitest::Test
    DOCS = File.expand_path("../docs", __dir__)
    GUIDE = File.join(DOCS, "settings.md")
    CELL = /\[([^\]]+)\]\(([^)#]+)#?([^)]*)\)/
    ROW = /\A\| `(\w+)` \| (`[^`]*`|required) \| #{CELL} \|\z/

    Row = Data.define(:name, :default, :file, :anchor)

    def table
        text = File.read(GUIDE)[/^## At a glance\n(.*?)^## /m, 1]
        refute_nil text, "no 'At a glance' part in docs/settings.md"
        text.lines.map(&:chomp).filter_map do |line|
            next unless line.start_with?("| `")
            row = ROW.match(line)
            refute_nil row, "a row the test cannot read: #{line}"
            Row.new(row[1].to_sym, row[2], row[4], row[5])
        end
    end

    def slug(heading)
        heading.delete("`").downcase.gsub(/[^\p{Alnum}\s_-]/, "")
               .strip.tr(" ", "-")
    end

    # The headings of `lines`, outside the code fences: [index, level,
    # slug].
    def headings(lines)
        fenced = false
        lines.each_with_index.filter_map do |line, at|
            fenced = !fenced if line.start_with?("```")
            found = line.match(/^(#+) (.*)/)
            [at, found[1].size, slug(found[2])] if found && !fenced
        end
    end

    # The part of `file` under the heading `anchor` names, to the next
    # heading of its level or above; the whole file for no anchor.
    def section(file, anchor)
        lines = File.readlines(File.join(DOCS, file))
        return lines.join if anchor.empty?
        heads = headings(lines)
        from, level, = heads.find { it.last == anchor }
        refute_nil from, "#{file} has no heading #{anchor}"
        stop = heads.find { it[0] > from && it[1] <= level }
        lines[from...(stop ? stop[0] : lines.size)].join
    end

    def test_every_setting_has_a_row_and_no_other_has
        names = Sesam::Settings::DEFAULTS.keys + [:store]
        assert_equal names.sort, table.map(&:name).sort
    end

    def test_each_default_is_the_one_in_the_code
        table.each do |row|
            want = row.name == :store ? "required" : nil
            want ||= "`#{Sesam::Settings::DEFAULTS.fetch(row.name).inspect}`"
            assert_equal want, row.default, row.name.to_s
        end
    end

    def test_store_is_what_new_requires
        assert_raises(ArgumentError) { Sesam::Settings.new }
    end

    def test_each_guide_linked_describes_its_setting
        table.each do |row|
            text = section(row.file, row.anchor)
            assert_match(/\b#{row.name}\b/, text, row.name.to_s)
        end
    end
end
