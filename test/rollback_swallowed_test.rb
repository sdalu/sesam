# frozen_string_literal: true

require "three_fronts"

# A rollback! the application swallows on Sequel, by a savepoint of its
# own around it or by rescuing Sequel's error: the store's transaction
# keeps nothing all the same and answers nil, so that a change, a spend,
# an invitation and a recovery link are refused or not handed over
# rather than taken for kept. Of SequelStore alone, whatever store the
# suite runs on: a JsonStore has no savepoint, nor Sequel's error.
class RollbackSwallowedTest < Minitest::Test
    include ThreeFronts

    SWALLOWED = {
        savepoint: lambda do |store|
            store.db.transaction(savepoint: true) { store.rollback! }
        end,
        rescued: lambda do |store|
            store.rollback!
        rescue Sequel::Error
            :logged
        end
    }.freeze

    NEW = "another long password"
    RECOVERY = { lasts: 3600, sessions: :end, passkeys: :keep,
                 password_on_passkey: :keep }.freeze
    REFUSED = [409, "change_refused"].freeze

    # Hooks whose changed and recovery_asked swallow a rollback by
    # `way`; `mailed` notes the links handed over, `told` the notices.
    class Undoing < Sesam::Web::Hooks
        def initialize(way, noted)
            super()
            @way = way
            @noted = noted
        end

        def changed(_ctx, _change, store) = @way.call(store)
        def recovery_asked(_ctx, _name, store) = @way.call(store)
        def reachable?(_ctx, _name) = true
        def notify(_ctx, *, **) = @noted << :told

        def send_invitation(_ctx, _name, _token)
            @noted << :mailed
            true
        end
    end

    def setup
        super
        @store = TestStore.sequel
        users.add("alice")
        users.password!("alice", PASSWORD)
        (@noted ||= []).clear
    end

    SWALLOWED.each do |name, way|
        define_method(:"test_a_change_#{name}_is_refused") { change(way) }
        define_method(:"test_a_block_#{name}_is_refused") { block(way) }
        define_method(:"test_a_spend_#{name}_is_refused") { spend(way) }
        define_method(:"test_a_link_#{name}_is_not_mailed") { link(way) }
        define_method(:"test_an_invitation_#{name}_is_nil") { invite(way) }
        define_method(:"test_each_transaction_#{name}_is_nil") { each_nil(way) }
    end

    # The application's own mark, by Sequel's: the outermost transaction
    # answers nil too.
    def test_a_transaction_the_application_marks_answers_nil
        got = @store.transaction do
            @store.db.rollback_on_exit
            :kept
        end
        assert_nil got
    end

    private

    # A change of sesam's, its hook swallowing the rollback.
    def change(way)
        each_undone(way) do |front, held|
            got = call("PUT", "/session/password",
                       { current: PASSWORD, password: NEW },
                       "HTTP_COOKIE" => held)
            assert_equal REFUSED, said(got), front
            assert_nil got.headers["set-cookie"], front
            assert users.password_match?("alice", PASSWORD), front
        end
    end

    # The application's own, in confirm!'s block.
    def block(way)
        route = lambda do |api, *|
            api.confirm!(api.body, kind: :mail) { |_, store| way.call(store) }
            [200, {}, ["done"]]
        end
        on_fronts(route) do |front|
            assert_equal REFUSED, said(own({ current: PASSWORD })), front
        end
    end

    # In spend!'s, the token open still.
    def spend(way)
        route = lambda do |api, *|
            api.spend!("email", api.body["token"]) { |store,| way.call(store) }
            [200, {}, ["done"]]
        end
        on_fronts(route) do |front|
            tokens = settings.tokens
            token = tokens.issue("app.email", "alice", store: @store)
            assert_equal REFUSED, said(own({ token: })), front
            refute_nil tokens.read("app.email", token, store: @store), front
        end
    end

    def link(way)
        each_undone(way) do |front|
            got = call("POST", "/session/recover", { who: "alice" })
            assert_equal [202, 0], [got.status, @store.count(:invites)], front
        end
    end

    def invite(way)
        assert_nil(users.invite("alice") { way.call(@store) })
        assert_equal 0, @store.count(:invites)
    end

    # The outermost, and one joining it once it is marked; not the next.
    def each_nil(way)
        inner = :unset
        outer = @store.transaction do
            @store.transaction { way.call(@store) }
            inner = @store.transaction { :inner }
            :outer
        end
        assert_equal [nil, nil], [inner, outer]
        assert_equal(:kept, @store.transaction { :kept })
    end

    # The application's route asked by alice, signed in.
    def own(body)
        call("POST", "/own", body, "HTTP_COOKIE" => signed_in[/\A[^;]*/])
    end

    def users = Sesam::Users.new(@store)

    # The block given each front, its hooks swallowing a rollback by
    # `way`, and alice's cookie; nothing told nor mailed after it.
    def each_undone(way)
        hooks = Undoing.new(way, @noted)
        on_fronts(->(*) { [200, {}, []] }, recovery: RECOVERY,
                                           hooks:) do |front|
            yield front, signed_in[/\A[^;]*/]
            @given.outbox.drain
            assert_empty @noted, front
        end
    end

    def settings(**) = @given = super
end
