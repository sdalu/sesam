# frozen_string_literal: true

require "cli_support"

# The moments a command writes, and those it goes by, are its clock's
# (clock:).
class CLIClockTest < Minitest::Test
    include CLISupport

    AT = Time.utc(2031, 5, 6, 7, 8, 9)
    CLOCK = Struct.new(:now).new(AT)

    def test_an_invitation_made
        said = timed("add", "carol", "--for", "2h")
        assert_equal "2031-05-06T09:08:09.000Z", said["expires_at"]
        token = said["link"][/#(\S+)/, 1]
        assert @users.invitation(token, now: AT + 7199)
        assert_nil @users.invitation(token, now: AT + 7201)
    end

    def test_a_user_added
        timed("add", "carol", "--for", "2h")
        said = timed("show", "carol")
        assert_equal %w[2031-05-06T07:08:09.000Z 2031-05-06T09:08:09.000Z],
                     said.values_at("created_at", "invited_until")
    end

    # Open by that clock, not by the machine's.
    def test_an_invitation_listed_then_withdrawn
        @users.invite("alice", seconds: 60, now: AT)
        assert_equal "2031-05-06T07:09:09.000Z",
                     timed("list").first["invited_until"]
        assert_equal 1, timed("uninvite", "alice")["withdrawn"]
    end

    def test_a_lock_and_a_key
        timed("lock", "alice")
        timed("key", "add", "alice")
        said = timed("show", "alice")
        assert_equal ["2031-05-06T07:08:09.000Z"] * 2,
                     [said["locked_at"], said["keys"].first["created_at"]]
    end

    def test_an_address
        timed("address", "add", "alice", "192.0.2.7")
        kept = @store.first(:user_addresses, user: "alice")
        assert_equal Sesam::Stamp.ms(AT), kept[:created_at]
    end

    private

    # What `words` answers, run by that clock.
    def timed(*words)
        assert_equal 0, cli(*words, "--json", clock: CLOCK), words.inspect
        json
    end
end
