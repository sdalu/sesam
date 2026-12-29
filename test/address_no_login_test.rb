# frozen_string_literal: true

require "configurations_support"
require "webauthn/fake_client"

# docs/configurations.md, "An address, no login": the user its second
# sample makes, known by an address alone, signs in by it, and changes
# it keeping their name and what hangs on it.
class AddressNoLoginTest < Minitest::Test
    include ConfigurationsSupport

    TITLE = "An address, no login"
    CAROL = "carol@example.org"
    MOVED = "carol@example.net"

    def setup
        super
        configured(TITLE)
        sample = [SECTIONS.fetch(TITLE).fetch(1), "token"].join("\n")
        @token = instance_eval(sample, "docs/configurations.md")
        @name = emails.key(CAROL)
        call(:post, "/session/invite", { token: @token, password: PASSWORD })
    end

    def test_the_user_made_signs_in_by_their_address
        assert_match(/\A\h{8}(-\h{4}){3}-\h{12}\z/, @name)
        assert_equal [200, @name],
                     [sign_in("Carol@Example.org"), reply.dig("data", "name")]
    end

    def test_an_address_changed_leaves_the_user_as_they_are
        key = users.key(@name)
        sign_in(CAROL)
        emails[@name] = MOVED
        assert_equal 200, call(:get, "/session"), "the session ended"
        assert_equal @name, users.key_owner(key)
        answers = [CAROL, MOVED].map { sign_in(it) }
        assert_equal [403, 200], answers
    end

    # The hook as the page writes it.
    def test_a_profile_shows_the_address
        hash = GUIDE[/\(`(\{ email: @emails\[name\] \})`\)/, 1]
        refute_nil hash, "the page's profile is not there"
        written = ["def profile(_ctx, name) =", hash].join(" ")
        @app.test_hooks.class_eval(written, "docs/configurations.md")
        sign_in(CAROL)
        call(:get, "/session")
        assert_equal CAROL, reply.dig("data", "email")
    end

    # What a device shows is the page's to say: an answer to options
    # whose user.name it changed verifies.
    def test_a_registration_answers_nothing_of_the_name_shown
        passkey = Sesam::Passkey.new(ORIGIN)
        keys = Sesam::Passkeys.new(@store)
        options = passkey.registration_for(@name, keys)
        assert_equal [@name, @name],
                     [options.user.name, options.user.display_name]
        made = WebAuthn::FakeClient.new(ORIGIN)
                                   .create(challenge: options.challenge,
                                           user_verified: true)
        refute_includes JSON.generate(made), @name
        assert passkey.register!(@name, made, options.challenge, keys)
    end

    private

    # The application's table the sample writes to, the hooks' too.
    def emails = @emails ||= {}

    def sign_in(name)
        call(:post, "/session/password", { name:, password: PASSWORD })
    end

    # The page's hooks, over that table.
    def page_hooks
        table = emails
        Class.new(PAGE_HOOKS) do
            define_method(:initialize) do
                super(emails: table, mail: ->(*) {})
            end
        end
    end
end
