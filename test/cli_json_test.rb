# frozen_string_literal: true

require "cli_support"

# What an application says of the usage and of --json: its notes, the
# form of an answer and of an error.
class CLIJsonTest < Minitest::Test
    include CLISupport

    class Formed < AppUsers
        private

        def usage_notes = ["See app-user(1)."]
        def json(data) = super({ format: 1, data: })

        def json_error(said, usage)
            JSON.generate({ error: said, usage: }.compact)
        end
    end

    # A command of its own, failing, whose undoing fails too.
    class Stuck < Formed
        command "stuck", "NAME", does: "what cannot be undone"

        private

        def stuck(call)
            shown_or(-> { raise Error, "the disk" }) do
                change(call) { true }
                raise Error, "the mail"
            end
        end
    end

    def test_an_answer_in_the_application_s_form
        assert_equal 0, cli("list", "--json", klass: Formed)
        assert_equal 1, json["format"]
        assert_equal "alice", json["data"].first["name"]
        assert_match(/\A\d{4}-\d\d-\d\dT.*Z\z/,
                     json["data"].first["created_at"])
    end

    def test_a_refusal_in_the_application_s_form
        assert_equal 1, cli("show", "zed", "--json", klass: Formed)
        assert_equal({ "error" => "no user zed" }, JSON.parse(err))
        assert_empty out
    end

    # Of a command, its own usage; the whole of standard error is JSON.
    def test_a_line_not_read_in_the_application_s_form
        { [] => /COMMAND/, %w[add] => /add NAME/,
          ["\xFF"] => /COMMAND/ }.each do |words, usage|
            assert_equal 2, cli("--json", *words, klass: Formed)
            said = JSON.parse(err)
            assert_match usage, said["usage"].first
            refute_empty said["error"]
            refute(said["usage"].any? { it.include?("\n") })
        end
    end

    # Each on a line of its own, JSON alike.
    def test_an_undoing_that_failed_in_the_application_s_form
        assert_equal 1, cli("stuck", "alice", "--json", klass: Stuck)
        first, second = err.lines.map { JSON.parse(it)["error"] }
        assert_match(/the mail/, first)
        assert_match(/undoing it failed \(the disk\)/, second)
    end

    # A mail server's words, in whatever bytes they came.
    def test_an_error_that_is_no_utf8
        { "bo\u00EEte pleine".b => "bo\u00EEte pleine",
          "bo\xEEte pleine" => "bo?te pleine" }.each do |given, said|
            klass = Class.new(Formed) do
                define_method(:deliver) { |*| raise given }
            end
            assert_equal 1, cli("invite", "alice", "--json", klass:)
            assert_includes JSON.parse(err)["error"], said
        end
    end

    def test_an_interrupt_writes_no_line_that_is_not_json
        klass = Class.new(Formed) do
            define_method(:deliver) { |*| raise Interrupt }
        end
        assert_equal [130, ""], [cli("invite", "alice", "--json", klass:), err]
    end

    def test_without_json_an_error_is_text
        assert_equal 1, cli("show", "zed", klass: Formed)
        assert_equal "app user: no user zed\n", err
    end

    # Nothing said by the application, an error is text with --json too.
    def test_an_application_with_no_form_of_its_own
        assert_equal 1, cli("show", "zed", "--json")
        assert_equal "app user: no user zed\n", err
    end

    def test_notes_below_the_usage_where_it_lists_commands
        [%w[help], %w[help key]].each do |words|
            cli(*words, klass: Formed)
            assert_equal "See app-user(1).\n", out.lines.last, words.inspect
        end
        cli("help", "invite", klass: Formed)
        refute_match(/app-user\(1\)/, out)
        cli("ad", klass: Formed)
        assert_equal "See app-user(1).\n", err.lines.last
    end
end
