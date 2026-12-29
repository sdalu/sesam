# frozen_string_literal: true

require "test_helper"
require "sesam/web"

# Change::KINDS is the one list of the kinds sesam itself tells
# notify, which an application's kind may not take
# (Change.applications!). Its routes name a kind as a Symbol of a
# word and what was done (`:passkey_added`, `:link_spent`): every such
# Symbol in the web layer is in the list, and every one of the list is
# named there, so a route given a new kind cannot leave it open to an
# application's change. A proof names the kind of the change it
# confirms alone (`:totp_removed`), and each it names is in the list
# too. README's list of them is the same, and so are
# its lists of the kinds changed and confirm_by are handed
# by the routes (all but :link_spent, which changes no way in).
class ChangeKindsTest < Minitest::Test
    WEB = File.expand_path("../lib/sesam/web", __dir__)
    PROOFS = File.expand_path("../lib/sesam/proofs", __dir__)
    NAMED = /(?<![\w:]):([a-z]+_(?:set|added|removed|ended|spent))\b/

    def named(dir = WEB)
        Dir["#{dir}/**/*.rb"].flat_map { File.read(it).scan(NAMED) }
                             .flatten.uniq.sort
    end

    def test_every_kind_named_in_the_web_layer_is_listed
        assert_empty named - kinds, "a kind of sesam's missing from KINDS"
    end

    def test_every_kind_a_proof_names_is_listed
        assert_empty named(PROOFS) - kinds,
                     "a kind a proof names missing from KINDS"
    end

    def test_every_listed_kind_is_named_in_the_web_layer
        assert_empty kinds - named, "a kind in KINDS no route names"
    end

    # README's list of sesam's own kinds, which an application's kind
    # may not take, is the list itself.
    def test_the_readme_lists_the_kinds
        assert_equal kinds, readme_listed, "README's list is not KINDS"
    end

    def test_the_readme_hooks_list_the_routes_kinds
        routes = kinds - %w[link_spent]
        %w[changed confirm_by].each do |hook|
            assert_equal routes, hook_listed(hook),
                         "README's #{hook} list is not KINDS but link_spent"
        end
    end

    private

    # The kinds README's entry for `hook`, the web's (given a ctx),
    # lists, the first run of them up to its "; for" that turns to the
    # application's own.
    def hook_listed(hook)
        entry = readme[/^- `#{hook}\(ctx,.*?(?=^- `)/m].to_s
        listed = entry[/\((`:[a-z_]+`.*?); for/m, 1]
        listed.to_s.scan(/`:([a-z_]+)`/).flatten.sort
    end

    def readme
        Dir[File.expand_path("../docs/*.md", __dir__)]
            .map { File.read(it) }.join("\n")
    end

    # The kinds README lists after "One of sesam's own", up to the
    # pointer to KINDS that closes the list.
    def readme_listed
        listed = readme[/One of sesam's own \((.*?): the list is/m, 1]
        listed.to_s.scan(/`:([a-z_]+)`/).flatten.sort
    end

    def kinds = Sesam::Web::Change::KINDS.map(&:to_s).sort
end
