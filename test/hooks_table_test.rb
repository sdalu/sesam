# frozen_string_literal: true

require "json"

require "test_helper"
require "sesam/web"

# What the two tables of docs/hooks.md's "At a glance" are read with:
# a row by its Markdown, a method's signature as declared, and the
# sources of the web layer.
module HooksGuide
    ROOT = File.expand_path("..", __dir__)
    GUIDE = File.join(ROOT, "docs/hooks.md")
    WEB = "#{ROOT}/lib/sesam/web".freeze
    ROW = /\A\| `(\w+\??)(\([^`]*\))?` \| (?:([^|]*?) \| )?(.*?) \|\z/

    Row = Data.define(:name, :signature, :runs, :default)

    # The rows of the table under the paragraph led by `lead`.
    def rows(lead)
        text = File.read(GUIDE)[/^## At a glance\n(.*?)^## /m, 1]
        refute_nil text, "no 'At a glance' part in docs/hooks.md"
        part = text[/#{Regexp.escape(lead)}.*?(?=\n\n[A-Z]|\z)/m]
        refute_nil part, "no table led by #{lead}"
        part.lines.map(&:chomp).filter_map { read(it) }
    end

    def read(line)
        return unless line.start_with?("| `")
        row = ROW.match(line)
        refute_nil row, "a row the test cannot read: #{line}"
        Row.new(row[1].to_sym, "#{row[1]}#{row[2]}".gsub(/\*\*\w+/, "**"),
                row[3], row[4])
    end

    # `name(ctx, a, b, **)`, as the method is declared (underscores
    # off its names, a keyword rest left anonymous).
    def signature(klass, name)
        names = klass.instance_method(name).parameters.map do |kind, arg|
            kind == :keyrest ? "**" : arg.to_s.delete_prefix("_")
        end
        "#{name}(#{names.join(", ")})"
    end

    def sources
        Dir["#{WEB}/**/*.rb"].to_h { [it, File.read(it)] }
    end
end

# docs/hooks.md opens with a table of every hook of
# Sesam::Web::Hooks (its signature, whether it runs inline or on the
# outbox, its default); this reads it back out of the Markdown and
# compares it with the class and with where lib/ calls each hook.
class HooksTableTest < Minitest::Test
    include HooksGuide

    LEAD = "Each hook"
    SIMPLE = %i[changed notify send_code check_password profile named
                reachable? send_invitation recovery_asked].freeze

    # Where each hook runs: the outbox for those RecoveryRoutes calls
    # after the answer and for notify, inline for the rest, and for one
    # a sign-in asks too (named).
    def outbox_hooks
        recovery = sources["#{WEB}/recovery_routes.rb"].scan(/hook\(:(\w+\??)/)
        notify = sources["#{WEB}/request.rb"][/:hook, :(notify)/, 1]
        (recovery.flatten + [notify]).compact.map(&:to_sym).uniq
    end

    def inline_hooks
        sources.except("#{WEB}/recovery_routes.rb").values.flat_map do |text|
            text.scan(/\bhook\(:(\w+\??)/).flatten
        end.map(&:to_sym).uniq
    end

    def required(hooks, name)
        hooks.method(name).parameters.count { it.first == :req }
    end

    def answers(hooks, name)
        given = Array.new(required(hooks, name) - 1)
        "`#{hooks.public_send(name, nil, *given).inspect}`"
    end

    def test_the_outbox_is_what_the_code_delivers
        text = sources["#{WEB}/recovery_routes.rb"]
        assert_includes text, "outbox.deliver(Outbox::Event.new(kind: :recover"
        assert_includes sources["#{WEB}/request.rb"],
                        "outbox.deliver(Outbox::Event.new(kind: :notify"
    end

    def test_every_hook_has_a_row_and_no_other_has
        names = Sesam::Web::Hooks::NAMES
        assert_equal names.sort, rows(LEAD).map(&:name).sort
    end

    def test_every_hook_is_called_where_the_table_says
        rows(LEAD).each do |row|
            runs = { "inline" => inline_hooks, "outbox" => outbox_hooks }
                   .select { |_, names| names.include?(row.name) }.keys
            assert_equal runs.join(", "), row.runs, row.name.to_s
        end
    end

    def test_each_signature_is_the_methods
        rows(LEAD).each do |row|
            assert_equal signature(Sesam::Web::Hooks, row.name), row.signature
        end
    end

    def test_each_simple_default_is_what_the_hook_answers
        hooks = Sesam::Web::Hooks.new
        rows(LEAD).select { SIMPLE.include?(it.name) }.each do |row|
            assert_equal answers(hooks, row.name), row.default, row.name.to_s
        end
    end

    def test_the_two_proof_hooks_say_per_proof
        rows(LEAD).reject { SIMPLE.include?(it.name) }.each do |row|
            assert_equal "per proof, below", row.default, row.name.to_s
        end
    end

    def test_second_by_asks_what_a_proof_asks_second
        hooks = Sesam::Web::Hooks.new
        usable = %w[passkey totp code]
        assert_equal %w[passkey totp],
                     hooks.second_by(nil, "a", "password", usable)
        assert_empty hooks.second_by(nil, "a", "passkey", usable)
    end

    def test_confirm_by_keeps_a_mailed_code_for_last
        hooks = Sesam::Web::Hooks.new
        assert_equal %w[totp], hooks.confirm_by(nil, "a", %w[password totp],
                                                :totp_removed)
        assert_equal %w[code], hooks.confirm_by(nil, "a", %w[code],
                                                :password_set)
    end
end

# The same table's second part, the two renderers of
# Sesam::Web::Replies.
class RepliesTableTest < Minitest::Test
    include HooksGuide

    LEAD = "The two renderers"

    def refusal_made
        message = Sesam::Message.new(code: :cross_origin)
        failed = Sesam::Web::Refused.new(403, message)
        Sesam::Web::Replies.new.refusal(nil, failed)
    end

    def test_every_renderer_has_a_row_and_no_other_has
        names = Sesam::Web::Replies::NAMES
        assert_equal names.sort, rows(LEAD).map(&:name).sort
    end

    def test_each_renderer_signature_is_the_methods
        rows(LEAD).each do |row|
            assert_equal signature(Sesam::Web::Replies, row.name),
                         row.signature
        end
    end

    def test_each_renderer_default_is_the_json_it_makes
        made = { answer: Sesam::Web::Replies.new.answer(nil, 1),
                 refusal: refusal_made }
        rows(LEAD).each do |row|
            type, body = made.fetch(row.name)
            keys = JSON.parse(body).keys.join(", ")
            assert_equal "application/json", type
            assert_equal "`application/json`, `{ #{keys} }`", row.default
        end
    end
end
