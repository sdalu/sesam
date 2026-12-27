# frozen_string_literal: true

require "test_helper"
require "sesam/web"

# Change::KINDS is the one list of the kinds sesam itself tells
# sesam_notify, which an application's purpose may not take
# (Change.applications!). Its routes name a kind as a Symbol of a
# word and what was done (`:passkey_added`, `:link_spent`): every such
# Symbol in the web layer is in the list, and every one of the list is
# named there, so a route given a new kind cannot leave it open to an
# application's change; README's list of them is the same.
class ChangeKindsTest < Minitest::Test
    WEB = File.expand_path("../lib/sesam/web", __dir__)
    NAMED = /(?<![\w:]):([a-z]+_(?:set|added|removed|ended|spent))\b/

    def named
        Dir["#{WEB}/**/*.rb"].flat_map { File.read(it).scan(NAMED) }
                             .flatten.uniq.sort
    end

    def test_every_kind_named_in_the_web_layer_is_listed
        assert_empty named - kinds, "a kind of sesam's missing from KINDS"
    end

    def test_every_listed_kind_is_named_in_the_web_layer
        assert_empty kinds - named, "a kind in KINDS no route names"
    end

    # README's list of sesam's own kinds, which an application's purpose
    # may not take, is the list itself.
    def test_the_readme_lists_the_kinds
        assert_equal kinds, readme_listed, "README's list is not KINDS"
    end

    private

    # The kinds README lists after "One of sesam's own", up to the
    # pointer to KINDS that closes the list.
    def readme_listed
        text = File.read(File.expand_path("../README.md", __dir__))
        listed = text[/One of sesam's own \((.*?): the list is/m, 1]
        listed.to_s.scan(/`:([a-z_]+)`/).flatten.sort
    end

    def kinds = Sesam::Web::Change::KINDS.map(&:to_s).sort
end
