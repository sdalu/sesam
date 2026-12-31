# frozen_string_literal: true

require "web_support"

# docs/configurations.md read back out of its Markdown (its sections'
# Ruby samples, its first table), and each configuration served as it
# is written there: its settings below the parts the page shares, with
# the page's own hooks where it mails links.
module ConfigurationsSupport
    include WebSupport

    GUIDE = File.read(File.expand_path("../docs/configurations.md", __dir__))
    # Each section's title, and its Ruby samples.
    SECTIONS = GUIDE.split(/^## /).drop(1).to_h do |text|
        [text.lines.first.chomp, text.scan(/^```ruby\n(.*?)^```/m).flatten]
    end.freeze
    SHARED, HOOKS = SECTIONS.fetch("What they share")
    PAGE_HOOKS = Module.new.tap { it.module_eval(HOOKS) }
                       .const_get(:MailHooks)

    # A row: a configuration, and what a lost password, a lost device
    # (a passkey, a phone), then both, take.
    ROW = /^\| \[(.+?)\]\(#.+?\) \| (.+?) \| (.+?) \| (.+?) \|$/
    TABLE = GUIDE.scan(ROW).to_h { |name, *cells| [name, cells] }.freeze

    SECRETS = { "SESSION_SECRET" => "s" * 40,
                "PASSKEY_HANDLE" => "h" * 40,
                "TOTP_SECRET" => "t" * 40 }.freeze
    MAILBOX = "alice@example.org"
    NEW = "another long password"

    private

    attr_reader :store, :conf

    # The configuration `name`, served on a store of its own, its links
    # mailed to @mailed.
    def configured(name)
        @store = TestStore.fresh
        { "alice" => ALICE, "bruno" => BRUNO }.each { keyed(*it) }
        @conf = made(SECTIONS.fetch(name).fetch(0))
        @app = TestApp.build(conf, @told, @profiles)
        @app.set :test_hooks, page_hooks if conf.recovery
        WebSupport.bind(@app)
        clear_cookies
    end

    # Rack::Test's session, on the application last served.
    def build_rack_test_session(_name)
        Rack::Test::Session.new(->(env) { @app.call(env) })
    end

    # The settings `code` makes, below the parts the page shares.
    def made(code)
        held = SECRETS.to_h { |name, _| [name, ENV.fetch(name, nil)] }
        ENV.update(SECRETS)
        sample = [SHARED, code, "settings"].join("\n")
        instance_eval(sample, "docs/configurations.md")
    ensure
        ENV.update(held)
    end

    # The page's hooks, made as WebSupport.bind makes a test's.
    def page_hooks
        mailed = @mailed = []
        Class.new(PAGE_HOOKS) do
            define_method(:initialize) do
                super(emails: { "alice" => MAILBOX },
                      mail: ->(to, text) { mailed << [to, text] })
            end
        end
    end
end
