# frozen_string_literal: true

require "tmpdir"

require "directory_served"
require "web_support"

# docs/hooks.md, "Passwords kept elsewhere", read back out of its
# Markdown and run as written: its hooks by net-ldap on a directory of
# the test's (DirectoryServed), its settings taken with them. Only the
# port, and whose certificate is trusted, are the test's.
class DirectorySampleTest < Minitest::Test
    include WebSupport

    GUIDE = File.read(File.expand_path("../docs/hooks.md", __dir__))
    HOOKS, SETTINGS = GUIDE[/^### Passwords kept elsewhere\n(.*?)^### /m, 1]
                      .scan(/^```ruby\n(.*?)^```/m).flatten
    module_eval(HOOKS, "docs/hooks.md")

    PEOPLE = "ou=people,dc=example,dc=org"
    DN = "uid=alice,#{PEOPLE}".freeze

    def setup
        super
        @answers = { [DN, PASSWORD] => 0 }
        @scratch = Dir.mktmpdir
        @directory = DirectoryServed.new(@answers, @scratch)
    end

    def teardown
        @directory.close
        FileUtils.remove_entry(@scratch)
        super
    end

    def test_a_right_password_a_wrong_one_and_a_name_unknown
        assert_equal %i[right wrong wrong],
                     [checked, checked("alice", "not it"), checked("zed")]
        assert_equal [DN, PASSWORD], @directory.asked.first
    end

    # 32, no such entry; 51 busy, 52 unavailable, 53 unwilling.
    def test_what_else_it_answers
        { 32 => :wrong, 51 => :unavailable, 52 => :unavailable,
          53 => :unavailable, close: :unavailable }.each do |code, said|
            @answers[[DN, PASSWORD]] = code
            assert_equal said, checked, code.inspect
        end
    end

    def test_one_too_slow_is_given_up
        @answers[[DN, PASSWORD]] = :hang
        real = Timeout.method(:timeout)
        soon = ->(_seconds, &block) { real.call(0.3, &block) }
        assert_equal :unavailable, Timeout.stub(:timeout, soon) { checked }
    end

    def test_one_not_there
        @directory.close
        assert_equal :unavailable, checked
    end

    # A name is one value of the DN, whatever it holds.
    def test_a_name_is_escaped
        checked("a,ou=x")
        assert_equal "uid=a\\,ou=x,#{PEOPLE}", @directory.asked.last.first
    end

    # A directory nobody vouches for is sent no password.
    def test_a_certificate_not_trusted_is_refused
        assert_equal :unavailable, checked(trusted: nil)
        assert_empty @directory.asked
    end

    def test_a_user_signs_in_by_it
        served = endpoint
        statuses = [PASSWORD, "not it", ""].map do |password|
            signed_in(served, password)
        end
        assert_equal [200, 403, 403], statuses
        assert_equal 2, @directory.asked.size, "an empty one was sent"
        @directory.close
        assert_equal 503, signed_in(served, PASSWORD)
    end

    private

    # What the sample's settings take of the application.
    attr_reader :store

    def proxies = []
    def passkey = Sesam::Passkey.new(ORIGIN)

    def endpoint
        Sesam::Web::Endpoint.new(
            settings: instance_eval(SETTINGS, "docs/hooks.md"),
            hooks: directory_hooks
        )
    end

    def directory_hooks
        DirectoryHooks.new(host: DirectoryServed::HOST, people: PEOPLE)
    end

    def signed_in(endpoint, password)
        body = JSON.generate({ name: "alice", password: })
        env = Rack::MockRequest.env_for("#{ORIGIN}/session/password",
                                        method: "POST", input: body,
                                        "CONTENT_TYPE" => "application/json",
                                        "REMOTE_ADDR" => WAN)
        reached { endpoint.call(env).first }
    end

    def checked(name = "alice", password = PASSWORD, **)
        reached(**) { directory_hooks.check_password(nil, name, password) }
    end

    # The block, net-ldap reaching the test's directory, trusting its
    # certificate unless told.
    def reached(trusted: @directory.authority, &)
        real = Net::LDAP.method(:new)
        made = lambda do |encryption:, port:, **given|
            assert_equal 636, port
            tls = { **encryption[:tls_options], ca_file: trusted }.compact
            real.call(encryption: { **encryption, tls_options: tls },
                      port: @directory.port, **given)
        end
        Net::LDAP.stub(:new, made, &)
    end
end
