# frozen_string_literal: true

require "openssl"
require "web_support"

# docs/hooks.md, "Passwords kept elsewhere", read back out of its
# Markdown: its hooks run on a directory of the test's, which stands for
# net-ldap (its names and answers as that gem documents them), and its
# settings taken.
class DirectorySampleTest < Minitest::Test
    include WebSupport

    GUIDE = File.read(File.expand_path("../docs/hooks.md", __dir__))
    HOOKS, SETTINGS = GUIDE[/^### Passwords kept elsewhere\n(.*?)^### /m, 1]
                      .scan(/^```ruby\n(.*?)^```/m).flatten

    # What the sample calls of net-ldap: `codes` the answer to a bind by
    # its username and password, an exception raised.
    module Net
        class LDAP
            class Error < StandardError; end
            Result = Data.define(:code)

            module DN
                def self.escape(text) = text.gsub(/([,+=])/) { "\\#{it}" }
            end

            class << self
                attr_accessor :codes, :made
            end

            def initialize(**given)
                self.class.made = given
            end

            # Its own names, as net-ldap has them.
            define_method(:bind) do
                auth = self.class.made.fetch(:auth)
                @code = LDAP.codes.fetch(auth.values_at(:username, :password),
                                         49)
                raise @code if @code.is_a?(Class)
                @code.zero?
            end
            define_method(:get_operation_result) { Result.new(@code) }
        end
    end

    module_eval(HOOKS.gsub(/^require .*$/, ""), "docs/hooks.md")

    DN = "uid=alice,ou=people,dc=example,dc=org"

    def test_what_the_directory_answers_is_said
        { 0 => :right, 49 => :wrong, 32 => :wrong, 51 => :unavailable,
          Errno::ECONNREFUSED => :unavailable, Net::LDAP::Error => :unavailable,
          Timeout::Error => :unavailable }.each do |code, said|
            assert_equal said, checked(code), code.inspect
        end
    end

    def test_a_name_is_escaped
        checked(0, "a,ou=x")
        assert_equal 'uid=a\,ou\=x,ou=people,dc=example,dc=org',
                     Net::LDAP.made.dig(:auth, :username)
    end

    def test_the_certificate_is_verified
        checked(0)
        assert_equal OpenSSL::SSL::VERIFY_PEER,
                     Net::LDAP.made.dig(:encryption, :tls_options, :verify_mode)
    end

    def test_its_settings_are_taken_with_its_hooks
        settings = instance_eval(SETTINGS, "docs/hooks.md")
        assert_predicate settings, :passwords_asked?
        assert_same settings, Sesam::Web::Endpoint.new(settings:, hooks:)
                                                  .settings
    end

    private

    # What the sample's settings take of the application.
    attr_reader :store

    def proxies = []
    def passkey = Sesam::Passkey.new(ORIGIN)

    def hooks
        DirectoryHooks.new(host: "ldap.example.org",
                           people: "ou=people,dc=example,dc=org")
    end

    def checked(code, name = "alice")
        Net::LDAP.codes = { [DN, PASSWORD] => code }
        hooks.check_password(nil, name, PASSWORD)
    end
end
