# frozen_string_literal: true

require "ipaddr"

module Sesam
    # A list of networks (192.0.2.0/24, ::1/128, one address), and
    # whether an address is in one of them: false for anything that is
    # not one address.
    class Networks
        # A network that does not parse.
        class Error < Sesam::Error; end

        # `given` as Networks: kept when it is one already.
        def self.of(given, name)
            given.is_a?(Networks) ? given : new(given, name)
        end

        # The IPv4 addresses as a dual-stack socket reports them.
        MAPPED = IPAddr.new("::ffff:0:0/96")

        # name: what the list is called, in a refusal.
        def initialize(given, name = "networks")
            @list = Array(given).map do |net|
                Networks.entry(Networks.copy(net), name).freeze
            end.freeze
            freeze
        rescue IPAddr::Error
            raise Error, "#{name}: networks, as 192.0.2.0/24 or ::1/128"
        end

        # `net` as a new IPAddr: one given stays the caller's, who could
        # change its prefix once the list is frozen.
        def self.copy(net)
            return IPAddr.new(net.to_s) unless net.is_a?(IPAddr)
            IPAddr.new("#{net}/#{net.prefix}")
        end

        # `net` as addresses are compared: a mapped IPv4 network as its
        # IPv4 one, since a peer is compared as its IPv4 and a mapped
        # entry kept as written would match no one (a trusted proxy
        # unknown, whose own address then speaks for all it forwards).
        # An IPv6 network wider than the mapped range and holding it is
        # refused: it reads as every IPv4 address, and matches none.
        def self.entry(net, name)
            return net unless net.ipv6?
            return net.native if net.prefix >= 96 && MAPPED.include?(net)
            return net unless net.include?(MAPPED)
            raise Error, "#{name}: #{net}/#{net.prefix} holds every IPv4 " \
                         "address, which IPv4 peers never match; give the " \
                         "IPv4 networks"
        end

        def include?(address)
            ip = Networks.address(address) or return false
            @list.any? { it.include?(ip) }
        end

        def to_a = @list

        # An IPv4 address a dual-stack socket reports as ::ffff:a.b.c.d,
        # as itself.
        def self.native(ip) = ip.ipv4_mapped? ? ip.native : ip

        # `text` as one address (IPAddr, a mapped IPv4 as its IPv4), or
        # nil: a network is none, since IPAddr would read 10.0.0.0/8 as
        # 10.0.0.0 once written out.
        def self.address(text)
            ip = IPAddr.new(text.to_s)
            native(ip) if one?(ip)
        rescue IPAddr::Error
            nil
        end

        # Whether `ip` is one address, not a wider network.
        def self.one?(ip) = ip.prefix == (ip.ipv4? ? 32 : 128)

        # `text` written as Networks compares it: a mapped IPv4 as its
        # IPv4; anything that is not one address, as given.
        def self.canonical(text) = address(text)&.to_s || text.to_s

        # The prefix one IPv6 subscriber is given at least, and takes
        # its addresses from at will.
        SUBSCRIBER = 64

        # `text` as failures are counted for it: an IPv6 address as its
        # /64, since whoever holds one address of it holds them all; an
        # IPv4 address as itself; anything else as given.
        def self.counted(text)
            ip = address(text)
            return canonical(text) unless ip&.ipv6?
            "#{ip.mask(SUBSCRIBER)}/#{SUBSCRIBER}"
        end
    end
end
