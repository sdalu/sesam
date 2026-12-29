# frozen_string_literal: true

require "test_helper"
require "sesam/web"
require "rack/mock"

# A write made by a thread already being killed (Thread#kill, a
# process's exit), in an ensure of its: a lone one is kept, on the
# store SESAM_STORE names, being whole whatever becomes of the thread; a
# transaction ending there keeps nothing, begun before or after
# (KilledTransactionTest), as its block may have been cut anywhere.
class DyingWriteTest < Minitest::Test
    USER = { name: "alice", name_key: "alice", created_at: 0 }.freeze
    KEY = { digest: "d", expires_at: 5 }.freeze

    # A row whose reading, inside the store's write, waits for good.
    class Held < Hash
        attr_accessor :reached

        def each(...) = held
        def transform_keys(...) = held

        private

        def held
            reached << true
            sleep
        end
    end

    def setup = @store = TestStore.fresh

    def test_a_lone_insert_or_claim_is_kept
        dying { @store.insert(:users, USER) }
        assert(dying { @store.claim(:spent, KEY) })
        assert_equal [1, 1], [@store.count(:users), @store.count(:spent)]
    end

    def test_a_lone_update_or_delete_is_kept
        @store.insert(:users, USER)
        dying { @store.update(:users, { password: "p" }, name: "alice") }
        assert_equal "p", @store.first(:users, name: "alice")[:password]
        dying { @store.delete(:users, name: "alice") }
        assert_equal 0, @store.count(:users)
        @store.insert(:spent, KEY)
        dying { @store.delete_before(:spent, :expires_at, 9) }
        assert_equal 0, @store.count(:spent)
    end

    def test_a_transaction_begun_while_dying_keeps_nothing
        ran = []
        dying do
            @store.transaction do
                @store.insert(:users, USER)
                @store.after_commit { ran << :commit }
                @store.after_rollback { ran << :rollback }
            end
        end
        assert_equal [0, [:rollback]], [@store.count(:users), ran]
    end

    def test_a_lone_write_cut_half_way_keeps_nothing
        %i[insert claim].each do |write|
            row = Held.new.merge!(USER)
            row.reached = Queue.new
            thread = Thread.new { @store.public_send(write, :users, row) }
            assert row.reached.pop(timeout: 10), "#{write} never began"
            thread.kill.join
            assert_equal 0, @store.count(:users), write
        end
    end

    private

    # The block's value, run in the ensure of a thread being killed.
    def dying
        ready, got = Array.new(2) { Queue.new }
        thread = Thread.new do
            ready << true
            sleep
        ensure
            got << yield
        end
        ready.pop
        thread.kill.join
        got.pop(timeout: 0)
    end
end

# A recovery link whose mail is cut by the process's exit, which kills
# the outbox's workers: withdrawn, so that it holds back no other ask
# after the restart.
class DyingMailTest < Minitest::Test
    ASK = { method: "POST", "CONTENT_TYPE" => "application/json",
            input: '{"who":"alice"}', "REMOTE_ADDR" => "192.0.2.1" }.freeze

    # Hooks whose mailer hands `mailing` its thread, then hangs.
    class Mailer < Sesam::Web::Hooks
        def initialize(mailing)
            super()
            @mailing = mailing
        end

        def reachable?(_ctx, _name) = true

        def send_invitation(_ctx, _name, _token)
            @mailing << Thread.current
            sleep
        end
    end

    def test_a_link_whose_mail_the_exit_cuts_is_withdrawn
        users = Sesam::Users.new(@store = TestStore.fresh)
        users.add("alice")
        mailing = Queue.new
        endpoint(mailing).call(Rack::MockRequest.env_for("/session/recover",
                                                         ASK))
        worker = mailing.pop(timeout: 10)
        assert users.recovering?("alice"), "no link was being mailed"
        worker.kill.join
        refute users.recovering?("alice"), "the link cut is still open"
    end

    private

    def endpoint(mailing)
        session = Sesam::Session.new("s" * 40, lifetime: 3600)
        settings = Sesam::Settings.new(
            store: @store, sign_in: %w[password], session:, fresh_for: 600,
            proxies: [],
            invitation: { sessions: :end },
            recovery: { lasts: 3600, sessions: :end }
        )
        Sesam::Web::Endpoint.new(settings:, hooks: Mailer.new(mailing))
    end
end
