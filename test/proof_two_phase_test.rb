# frozen_string_literal: true

require "minitest/mock"

require "web_support"

# A change checks its costly proofs before its transaction (Proof#checked,
# writing nothing), then spends what they hold inside it (Proof#spent!):
# a slow check holds no write lock, so another writer goes on meanwhile;
# and a passkey verified against its record as read is refused where
# the record's counter moved before the transaction.
class ProofTwoPhaseTest < Minitest::Test
    include WebSupport

    def app
        @app ||= super.tap do |built|
            built.post("/change") do
                sesam_answer({ name: sesam_confirm!(sesam_body) { nil } })
            end
        end
    end

    def test_a_slow_password_check_holds_no_write_lock
        signed_in_as_alice
        wrote = writes_meanwhile(Sesam::Password, :match?) do
            call(:post, "/change", { current: PASSWORD })
        end
        assert_equal 200, last_response.status
        assert wrote, "another writer waited out the password's check"
    end

    def test_a_passkey_whose_counter_moved_before_the_change_is_refused
        assertion = asserted_by_a_second_passkey
        moved = ->(*) { @store.update(:passkeys, { sign_count: 99 }) }
        stubbed(app.settings.sesam.passkey, :verified, moved) do
            assert_refusal 403, "passkey_refused",
                           call(:post, "/change", { credential: assertion }),
                           "a passkey kept though its counter moved"
        end
    end

    private

    # Whether a write by another thread, started once `object`'s
    # `name` has run, completed while the request went on (2 seconds
    # given); the thread is then waited for, whatever it met.
    def writes_meanwhile(object, name, &)
        done = writer = nil
        hook = lambda do
            writer = Thread.new { Sesam::Users.new(@store).add("carol") }
            writer.report_on_exception = false
            done = !writer.join(2).nil?
        end
        stubbed(object, name, hook, &)
        settled(writer)
        done
    end

    # `writer` waited for, what it raised dropped: a write refused for
    # the lock is what the test reads through `done`.
    def settled(writer)
        writer&.join(10)
    rescue StandardError
        nil
    end

    # `object`'s `name` running itself, then `after`.
    def stubbed(object, name, after, &)
        original = object.method(name)
        object.stub(name, lambda { |*args, **kw|
            original.call(*args, **kw).tap { after.call }
        }, &)
    end

    # alice signed in, a passkey of hers registered and offered as a
    # second proof: an assertion of it.
    def asserted_by_a_second_passkey
        @given = { second: %w[passkey] }
        @client = WebAuthn::FakeClient.new(ORIGIN)
        signed_in_as_alice
        register
        asserted
    end

    def register
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = @client.create(challenge: reply.dig("data", "challenge"),
                              user_verified: true)
        call(:post, "/passkeys", { credential: made, label: "phone" })
    end

    def asserted
        call(:post, "/session/confirm/challenge")
        @client.get(challenge: reply.dig("data", "challenge"),
                    user_verified: true)
    end
end
