# frozen_string_literal: true

require "web_support"

# Passwords kept elsewhere (Settings#passwords_asked?): the directory a
# Hash (@directory), nil for one that is down, and what it was asked
# (@asked).
module PasswordsAskedSupport
    include WebSupport

    MAIL = "alice@example.org"

    def setup
        super
        @given = { passwords: :asked }
        @directory = { "alice" => PASSWORD }
        @asked = []
        asking { |_ctx, name, password| looked_up(name, password) }
    end

    private

    # What the hook check_password does, run as the test.
    def asking(&block)
        @app ||= WebSupport.bind(asked_app)
        @asking = block
    end

    # The application's class made with the hook, since the setting is
    # refused without.
    def asked_app
        test = self
        app = TestApp.build(settings(**@given), @told, @profiles)
        app.test_hooks.define_method(:check_password) do |*given|
            test.instance_exec(*given, &test.instance_variable_get(:@asking))
        end
        app
    end

    def looked_up(name, password)
        @asked << name
        return :unavailable unless @directory
        @directory[name] == password ? :right : :wrong
    end

    def sign_in(name = "alice", password = PASSWORD, **)
        call(:post, "/session/password", { name:, password: }, **)
    end
end
