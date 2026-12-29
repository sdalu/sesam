# frozen_string_literal: true

require "web_support"

# A marked session, given by someone acting as its user, confirms
# nothing, though its user has a password they could give: the page is
# told so (GET /session), as confirm! then rules.
class MarkedConfirmsNothingTest < Minitest::Test
    include WebSupport

    def test_the_page_is_told_it_confirms_nothing
        users.password!("alice", PASSWORD)
        call(:post, "/as/alice", peer: LAN)
        assert_equal 200, call(:get, "/session")
        assert_equal ["alice", "as", []],
                     reply["data"].values_at("name", "how", "confirm")
    end
end
