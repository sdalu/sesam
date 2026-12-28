# frozen_string_literal: true

require "web_support"

# A hook the outbox runs finds an Api (ctx.api) of a request already
# answered, its env a copy: every operation that reads the caller or
# writes an answer raises Sesam::Error naming it and the outbox, so that
# none acts on the copy; the Settings stay. A hook run on the request
# itself finds the request's own Api.
class OutboxApiTest < Minitest::Test
    include WebSupport

    NEW = "a new password, long enough"

    # Each operation with arguments it would take.
    CALLS = { admit!: [], same_origin!: [], who: [], caller: [],
              sign_in: ["alice"], user!: [], fresh!: [], confirm!: [{}],
              link: ["alice"], token: %w[email alice], spend!: %w[email t],
              tell: [], refuse: [403, :sign_in_refused], body: [],
              answer: [{}] }.freeze

    def test_every_operation_of_the_caller_or_the_answer_is_refused
        assert_equal Sesam::Web::Api.public_instance_methods(false).sort,
                     (CALLS.keys + Sesam::Web::OutboxApi::KEPT).sort
        refused = notified { |api| CALLS.to_h { [it, raised(api, it)] } }
        CALLS.each_key do |name|
            said = /\Asesam: api\.#{Regexp.escape(name)} in a hook the outbox/
            assert_match said, refused[name], "#{name} acted on the copy"
        end
    end

    def test_the_settings_stay
        seen = notified { [it.settings, it.open?] }
        assert_same app.test_settings, seen.first
        refute seen.last
    end

    # The very Api the application's route holds, not one of its
    # class: a copy would be refused nothing, and act on nothing.
    def test_a_hook_on_the_request_finds_its_own_api
        route, hook = own_change_apis
        refute_nil hook, "the hook was not called"
        assert_same route, hook
    end

    private

    # What the block made of the Api the notify of a password change
    # finds.
    def notified(&block)
        seen = []
        hooks.define_method(:notify) do |ctx, *, **|
            seen << block.call(ctx.api)
        end
        changed
        seen.first or flunk "notify was not told"
    end

    # The Api an application's route changing (confirm! of a kind of
    # its own) holds, and the one its changed hook finds.
    def own_change_apis
        apis = []
        own_change(apis)
        hooks.define_method(:changed) { |ctx, *| apis << ctx.api }
        signed_in_as_alice
        assert_equal 200, call(:post, "/own/change", { current: PASSWORD })
        apis
    end

    # POST /own/change, writing down the Api it holds in `apis`.
    def own_change(apis)
        app.post("/own/change") do
            apis << sesam
            sesam.confirm!(sesam.body, kind: :noted) { nil }
            sesam.answer({})
        end
    end

    def changed
        signed_in_as_alice
        call(:put, "/session/password", { current: PASSWORD, password: NEW })
        assert_equal 200, last_response.status
    end

    def raised(api, name)
        api.public_send(name, *CALLS[name])
        "#{name} returned"
    rescue Sesam::Error => e
        e.message
    end
end
