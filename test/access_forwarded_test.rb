# frozen_string_literal: true

require "web_support"

# The gate behind proxies: the socket peer a local proxy (127.0.0.1),
# an outer one on the LAN (192.0.2.5), both trusted to say whom they
# forward in Forwarded. The caller is the hop nearest the right that is
# no proxy: a LAN phone through the local proxy is the LAN; anyone
# through the outer proxy is not, whatever they write to the left; a
# chain of proxies alone, a hop naming no address, or a header from an
# untrusted peer admits nothing. X-Forwarded-For alone never admits:
# it is read only to check Forwarded, which a proxy writing it may have
# passed through from the client; and a LAN peer that is no proxy,
# sending either header, is not the LAN.
class AccessForwardedTest < Minitest::Test
    include WebSupport

    LOCAL  = "127.0.0.1"
    OUTER  = "192.0.2.5"
    PHONE  = "192.0.2.21"
    REMOTE = "203.0.113.7"

    def access = super(lan: ["192.0.2.0/24"], proxies: [LOCAL, OUTER])

    def test_a_lan_phone_through_the_local_proxy_is_the_lan
        found = through("for=#{PHONE};proto=http")
        assert_equal [:lan, "lan:#{PHONE}"], [found.verdict, found.name]
    end

    def test_a_caller_through_the_outer_proxy_is_not
        assert_predicate through("for=#{REMOTE}", "for=#{OUTER}"), :refused?
    end

    def test_a_lan_address_written_to_the_left_changes_nothing
        assert_predicate through("for=#{PHONE}", "for=#{REMOTE}",
                                 "for=#{OUTER}"), :refused?
    end

    def test_a_chain_of_proxies_alone_admits_nothing
        assert_predicate through("for=#{OUTER}"), :refused?
        assert_predicate access.caller_for(from(LOCAL)), :refused?
    end

    def test_a_hop_naming_no_address_admits_nothing
        assert_predicate through("for=unknown", "for=#{OUTER}"), :refused?
        assert_predicate through("proto=https", "for=#{OUTER}"), :refused?
    end

    # The client counted when every hop is a proxy: the leftmost.
    def test_an_exhausted_chain_gives_the_leftmost_hop
        env = from(LOCAL, "HTTP_FORWARDED" => "for=#{OUTER}, for=#{LOCAL}")
        assert_equal OUTER, client(env)
        assert_equal REMOTE,
                     client(from(LOCAL, "HTTP_FORWARDED" =>
                                        "for=#{REMOTE}, for=#{OUTER}"))
    end

    def test_x_forwarded_for_alone_never_admits
        env = from(LOCAL, "HTTP_X_FORWARDED_FOR" => PHONE)
        assert_predicate access.caller_for(env), :refused?
    end

    # A proxy writing X-Forwarded-For may pass the client's Forwarded
    # through: where the two disagree, Forwarded may be the client's.
    def test_an_x_forwarded_for_naming_another_client_admits_nothing
        assert_predicate both("for=#{PHONE}", REMOTE), :refused?
        assert_predicate both("for=#{PHONE}", "#{PHONE}, #{REMOTE}"),
                         :refused?
    end

    def test_an_x_forwarded_for_naming_no_client_admits_nothing
        ["unknown", OUTER, "", "#{PHONE},"].each do |hops|
            assert_predicate both("for=#{PHONE}", hops), :refused?, hops
        end
        assert_predicate both("for=unknown", "unknown"), :refused?
    end

    # Walked as Forwarded is: from the right, past each proxy, each hop
    # canonical.
    def test_an_x_forwarded_for_naming_the_same_client_keeps_the_lan
        [PHONE, "#{REMOTE}, #{PHONE}", "#{PHONE}, #{OUTER}",
         " ::ffff:#{PHONE} "].each do |hops|
            found = both("for=#{PHONE}", hops)
            assert_equal [:lan, "lan:#{PHONE}"], [found.verdict, found.name],
                         hops
        end
    end

    # An undeclared proxy, or a client writing the headers.
    def test_a_lan_peer_no_proxy_with_either_header_is_not_the_lan
        assert_equal :lan, access.caller_for(from(PHONE)).verdict
        [{ "HTTP_FORWARDED" => "for=#{PHONE}" },
         { "HTTP_X_FORWARDED_FOR" => PHONE }].each do |headers|
            assert_predicate access.caller_for(from(PHONE, **headers)),
                             :refused?, headers
        end
    end

    # Only the LAN verdict is withheld: a key admits as anywhere, and
    # the client read stays Forwarded's, the conflict said beside it
    # (what counts an address refuses it: ForwardedConflictTest).
    def test_a_withheld_lan_leaves_credentials_and_the_client
        env = from(PHONE, "HTTP_X_FORWARDED_FOR" => PHONE,
                          "HTTP_AUTHORIZATION" => "Bearer #{ALICE}")
        found = access.caller_for(env)
        assert_equal [:credential, "alice"], [found.verdict, found.name]
        env = from(LOCAL, "HTTP_FORWARDED" => "for=#{PHONE}",
                          "HTTP_X_FORWARDED_FOR" => REMOTE)
        assert_equal PHONE, client(env)
        assert_predicate access.reading(env), :conflict?
        assert_equal PHONE, client(from(PHONE, "HTTP_FORWARDED" =>
                                               "for=#{REMOTE}"))
    end

    # A malformed rightmost element, an unterminated quote swallowing
    # the proxy's own hop: the walk reads [""], no client, so it is no
    # one to count as "".
    def test_a_malformed_rightmost_element_is_a_conflict
        ['for="x', "for=#{PHONE}, for=\"x", "for=#{PHONE}, for=1.2.3.4:x"]
            .each do |header|
            env = from(LOCAL, "HTTP_FORWARDED" => header)
            assert_predicate access.reading(env), :conflict?, header
            assert_predicate access.caller_for(env), :refused?, header
        end
        refute_predicate access.reading(from(LOCAL, "HTTP_FORWARDED" =>
                                                    "for=#{PHONE}")),
                         :conflict?
        refute_predicate access.reading(from(LOCAL)), :conflict?
    end

    def test_an_untrusted_peer_s_header_is_not_read
        env = from(REMOTE, "HTTP_FORWARDED" => "for=#{PHONE}")
        assert_predicate access.caller_for(env), :refused?
    end

    # A dual-stack socket reports an IPv4 peer as ::ffff:a.b.c.d: the
    # same address, trusted and counted as such.
    def test_a_mapped_address_is_its_ipv4_one
        env = from("::ffff:#{LOCAL}", "HTTP_FORWARDED" => "for=#{PHONE}")
        assert_equal PHONE, client(env)
        assert_equal "lan:#{PHONE}", access.caller_for(env).name
        assert_equal "192.0.2.9", client(from("::ffff:192.0.2.9"))
    end

    private

    # The client the headers say (Access#reading).
    def client(env) = access.reading(env).client

    # A request from the local proxy bearing the hops given.
    def through(*hops)
        access.caller_for(from(LOCAL, "HTTP_FORWARDED" => hops.join(", ")))
    end

    # A request from the local proxy bearing both headers.
    def both(forwarded, x_forwarded_for)
        access.caller_for(from(LOCAL, "HTTP_FORWARDED" => forwarded,
                                      "HTTP_X_FORWARDED_FOR" =>
                                          x_forwarded_for))
    end
end
