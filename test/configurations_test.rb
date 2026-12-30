# frozen_string_literal: true

require "lost_proofs"

# docs/configurations.md holds: each configuration is served as it is
# written there, and each cell of its first table is what a user is
# left with, found by trying every way back (LostProofs).
class ConfigurationsTest < Minitest::Test
    include LostProofs

    NONE = "—"
    LOSSES = %w[password device both].freeze

    def test_each_configuration_has_a_row_and_no_other_has
        made = SECTIONS.keys - ["Choosing one", "What they share"]
        assert_equal made.sort, TABLE.keys.sort
        made.each { refute_empty SECTIONS.fetch(it), it }
    end

    TABLE.each do |name, cells|
        LOSSES.zip(cells) do |loss, cell|
            next if cell == NONE
            slug = "#{name} lost #{loss}".downcase.gsub(/[^a-z]+/, "_")
            define_method("test_#{slug}") do
                assert_equal cell, ways_back(name, loss)
            end
        end
    end

    # A dash: what nobody there holds.
    def test_a_dash_is_a_proof_the_configuration_does_not_take
        TABLE.each do |name, cells|
            configured(name)
            held = [passwords?, !device.nil?]
            assert_equal [*held, held.all?], cells.map { it != NONE }, name
        end
    end

    # The page's hook keeps to what docs/hooks.md asks of one that signs
    # in by an address.
    def test_the_hooks_name_one_user_whatever_the_case
        emails = { "alice" => MAILBOX, "bruno" => "b@x", "carol" => "B@X" }
        hooks = PAGE_HOOKS.new(emails:, mail: nil)
        found = [MAILBOX.upcase, "b@x", "zed@x"].map { hooks.named(nil, it) }
        assert_equal ["alice", nil, nil], found
    end

    def test_no_mail_makes_no_link
        configured("No mail")
        assert_equal 404, call(:post, "/session/recover", { who: MAILBOX })
    end

    # The passkey held before a link: kept or dropped, as its section
    # says.
    def test_a_link_leaves_the_passkeys_its_section_says
        { "Password or passkey" => true, "Passkey alone" => false }
            .each do |name, kept|
            assert linked?(name), name
            assert_equal kept, signed_by_passkey == 200, name
        end
    end

    # Beside the passkey kept, which still signs in; the password they
    # had does not.
    def test_a_link_may_add_a_passkey_to_password_or_passkey
        holding("Password or passkey")
        call(:post, "/session/recover", { who: MAILBOX })
        assert spent_on_passkey?(@mailed.last.last.split("#").last)
        assert_equal [2, 403, 200], [store.count(:passkeys), signed(PASSWORD),
                                     signed_by_passkey]
    end

    def test_a_second_proof_is_asked_of_who_holds_one
        ["Password, then passkey",
         "Password, then an app's code"].each do |name|
            holding(name)
            assert_equal 202, signed(PASSWORD), name
            users.password!("bruno", PASSWORD)
            assert_equal 200, call(:post, "/session/password",
                                   { name: "bruno", password: PASSWORD }), name
        end
    end

    def test_the_home_network_admits_and_proves_nobody
        configured("Home network")
        assert_equal 200, call(:get, "/secret", peer: LAN)
        assert_equal 403, call(:post, "/proof", {}, peer: LAN)
        assert_equal [401, 200], from_elsewhere
    end

    def test_programs_alone_are_admitted_by_their_key
        configured("Programs alone")
        assert_equal [401, 200], from_elsewhere
    end

    private

    # Off the network: with nothing, then with a key.
    def from_elsewhere
        [call(:get, "/secret"),
         call(:get, "/secret", "HTTP_AUTHORIZATION" => "Bearer #{ALICE}")]
    end
end
