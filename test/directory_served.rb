# frozen_string_literal: true

require "net/ldap"
require "openssl"
require "socket"

# A directory of the test's own, speaking LDAP over TLS on a port of
# 127.0.0.1: it answers simple binds alone, by `answers` ([dn, password]
# => an LDAP result code, 49 for any other), :hang to say nothing and
# :close to hang up; what it was asked, in order (`asked`). Its
# certificate is signed by itself (`authority`, a file).
class DirectoryServed
    HOST = "localhost"
    INVALID = 49

    attr_reader :port, :asked, :authority

    def initialize(answers, scratch)
        @answers = answers
        @asked = []
        @authority = File.join(scratch, "directory.pem")
        @server = TCPServer.new("127.0.0.1", 0)
        @port = @server.addr[1]
        secured(OpenSSL::PKey::EC.generate("prime256v1"))
        @serving = Thread.new { serve }
    end

    def close
        @serving.kill.join
        @server.close
    end

    private

    def secured(key)
        certificate = certified(key)
        File.write(@authority, certificate.to_pem)
        @context = OpenSSL::SSL::SSLContext.new
        @context.cert = certificate
        @context.key = key
    end

    def certified(key)
        made = OpenSSL::X509::Certificate.new
        made.version = 2
        made.serial = 1
        made.subject = made.issuer = OpenSSL::X509::Name.new([["CN", HOST]])
        made.public_key = key
        made.not_before = Time.now - 60
        made.not_after = Time.now + 3600
        extended(made)
        made.sign(key, "SHA256")
    end

    def extended(made)
        factory = OpenSSL::X509::ExtensionFactory.new(made, made)
        { "basicConstraints" => "CA:TRUE",
          "subjectAltName" => "DNS:#{HOST}" }.each do |name, value|
            made.add_extension(factory.create_extension(name, value))
        end
    end

    # One connection after another; a client gone, or that trusts no
    # such certificate, is the next one's turn.
    def serve
        loop do
            socket = @server.accept
            answer(OpenSSL::SSL::SSLSocket.new(socket, @context).accept)
        rescue OpenSSL::SSL::SSLError, SystemCallError, IOError
            next
        ensure
            socket&.close
        end
    end

    def answer(client)
        id, bind = client.read_ber(Net::LDAP::AsnSyntax)
        @asked << bind.values_at(1, 2).map(&:to_s)
        code = @answers.fetch(@asked.last, INVALID)
        return client.read_ber if code == :hang
        client.write(result(id, code)) unless code == :close
    end

    def result(id, code)
        said = [code.to_ber_enumerated, "".to_ber, "".to_ber]
        [id.to_ber, said.to_ber_appsequence(Net::LDAP::PDU::BindResult)]
            .to_ber_sequence
    end
end
