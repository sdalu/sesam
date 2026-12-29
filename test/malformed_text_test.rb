# frozen_string_literal: true

require "web_support"

# Text that is no valid UTF-8, or written in another encoding, where an
# address, a code or a header is read: no address, no code, a hop
# naming no one, as any other malformed text is.
class MalformedTextTest < Minitest::Test
    include WebSupport

    BAD = ["\xff", "192.0.2.7\xff", "\xff".b, "é",
           "192.0.2.7".encode("UTF-16LE")].freeze

    def test_an_address_is_refused_as_malformed
        BAD.each do |text|
            error = assert_raises(Sesam::Users::Error, text.inspect) do
                users.address!("alice", text)
            end
            assert_equal :address_malformed, error.said.code
            assert_predicate error.message, :valid_encoding?
            assert_equal Encoding::UTF_8, error.message.encoding
        end
        assert_empty users.addresses_of("alice")
    end

    def test_no_user_is_known_at_one
        BAD.each { assert_nil users.address_owner(it), it.inspect }
    end

    def test_no_network_holds_one
        lan = Sesam::Networks.new(["0.0.0.0/0", "2001:db8::/32"])
        BAD.each { refute lan.include?(it), it.inspect }
        assert_raises(Sesam::Networks::Error) { Sesam::Networks.new(["\xff"]) }
    end

    def test_no_code_is_one
        totp = Sesam::Totp.new("k" * 32, issuer: "App")
        secret = totp.generate
        ["\xff", "12345\xff", "123456".encode("UTF-16LE")].each do |text|
            assert_nil totp.step_of(secret, text), text.inspect
        end
    end

    # The hops a proxy added after one are still read.
    def test_a_hop_holding_one_names_no_address
        forwarded = Sesam::Forwarded
        assert_equal ["\xff", "192.0.2.7"],
                     forwarded.fors("for=\xff, for=192.0.2.7")
        assert_equal ["", "192.0.2.7"],
                     forwarded.fors("\xff=1, for=192.0.2.7")
        assert_equal ["\xff", "192.0.2.7"],
                     forwarded.x_fors("\xff, 192.0.2.7")
    end

    def test_a_request_bearing_one_is_refused_off_the_lan
        gate = access(proxies: ["192.0.2.5"])
        %w[HTTP_FORWARDED HTTP_X_FORWARDED_FOR].each do |header|
            env = from("192.0.2.5", header => "for=\xff")
            assert_predicate gate.caller_for(env), :refused?, header
        end
        assert_predicate gate.caller_for(from("\xff")), :refused?
    end

    # What is no text goes, as a control character does.
    def test_a_passkey_s_label_loses_what_is_no_text
        label = Sesam::Passkey.method(:label)
        assert_nil label.call("\xff")
        assert_equal "phone", label.call("ph\xffone\xff")
        latin = "Zoé".encode("ISO-8859-1")
        assert_equal "Zoé", label.call(latin)
        assert_equal "phone", label.call("phone".encode("UTF-16LE"))
    end
end
