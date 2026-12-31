# frozen_string_literal: true

require "ipaddr"

module Sesam
    class Users
        # What a user is besides a name and a way in (Users): the LAN
        # addresses they are known at, and their generations (Gens), which
        # ending their sessions renews.
        module Account
            # A LAN address `name` is known at: a caller from it on a
            # trusted network is named for them (a name, not a proof). Not
            # loopback, which is every caller through a socket or a
            # proxy on this machine; an IPv6 link-local one with its
            # interface (fe80::aa%em0).
            def address!(name, address, now: Time.now)
                ip = person_ip(address)
                @store.transaction do
                    name = held!(name)
                    @store.delete(:user_addresses, address: ip.to_s)
                    @store.insert(:user_addresses,
                                  { address: ip.to_s, user: name,
                                    created_at: Stamp.ms(now) })
                end
            end

            def unaddress!(name, address)
                @store.transaction do
                    mine = { user: held!(name), address: ip_of(address).to_s }
                    next unless @store.delete(:user_addresses, **mine).zero?
                    raise Error.new(:address_unknown, name: mine[:user],
                                                      address: address.to_s)
                end
            end

            def addresses_of(name)
                @store.all(:user_addresses, order: [:address],
                                            user: found!(name))
                      .map { it[:address] }
            end

            # Whose LAN address `peer` is, or nil.
            def address_owner(peer)
                get(:user_addresses, :user, address: ip_of(peer).to_s)
            rescue Error
                nil
            end

            # `name`'s identity (Identity: name and generations from one
            # read of their row, whatever its case, the row locked
            # (Store#locked) for what the transaction issues under it),
            # given `how`; nil for no such user, or one locked.
            def identity(name, how:, at: Time.now)
                Identity.admitted(row_held(name), how:, at:)
            end

            # #gens of a user let in: nil for none, or one locked, by one
            # read of their row, held as #gens holds it.
            def admitted_gens(name)
                Identity.admitted(row_read(name), how: nil)&.gens
            end

            # `name`'s generations (Gens), whatever its case, nil for no
            # such user: a session's or a token's check reads them for a
            # user who may be gone, and refuses it. Inside a transaction
            # their row is locked (Store#locked), what is checked against
            # them being written in it; outside one (the gate reading a
            # session's) a plain read, which takes no write lock.
            def gens(name)
                row = row_read(name) or return nil
                Gens.new(sessions: row[:sessions_gen], given: row[:given_gen],
                         ways: row[:ways_gen])
            end

            # A change of `name`'s way in (`name` as kept), in the
            # transaction of the write making it: their ways generation
            # renewed, so that what waits between two calls (a second
            # step, a ceremony) closes and a change proved before is
            # refused, and their recovery links withdrawn
            # (#recovery_withdrawn!). Guarded Users (#initialize) leave
            # the renewal to their Web::Change, whose guard made it
            # already and whose held generations are the ones before.
            def ways_changed!(name)
                unless @guarded
                    @store.update(:users, { ways_gen: Store.random_id }, name:)
                end
                recovery_withdrawn!(name)
            end

            # Every session `name` holds, ended (a password set or reset, a
            # sign-out everywhere): a new sessions generation, which none
            # was given under, and no row left of them (Sessions).
            def end_sessions!(name)
                @store.transaction do
                    name = held!(name)
                    @store.delete(:user_sessions, user: name)
                    @store.update(:users, { sessions_gen: Store.random_id },
                                  name:)
                end
            end

            # What was given on `name`'s behalf, ended: a session someone
            # acting as them holds, a one-shot link, an application's
            # token no longer counts (a new given generation); their own
            # sessions stay.
            def end_given!(name)
                name = found!(name)
                @store.update(:users, { given_gen: Store.random_id }, name:)
            end

            private

            # The user's row, held inside a transaction, which may write
            # by what it reads; plain outside one.
            def row_read(name)
                @store.in_transaction? ? row_held(name) : row_named(name)
            end

            # `address` as one person's: Error for loopback, which is
            # every caller through a socket or a proxy here, and for a
            # link-local IPv6 address without its interface, which a
            # peer is always reported with, or any other with one, which
            # no peer is: it would match no caller.
            def person_ip(address)
                ip_of(address).tap do |ip|
                    raise Error.new(:address_loopback, address: ip.to_s) if
                        ip.loopback?
                    zoned!(ip) if ip.ipv6?
                end
            end

            # Refuses the IPv6 address `ip` naming no interface where it is
            # link-local (fe80::/10), or one where it is not.
            def zoned!(ip)
                local = Networks.link_local?(ip)
                return if local == !ip.zone_id.nil?
                raise Error.new(:address_link_local, address: ip.to_s) if local
                raise Error.new(:address_interface, address: ip.to_s)
            end

            # `address` as one IPAddr, an IPv4 mapped into IPv6 as its
            # IPv4 (Networks.native), as the peer a dual-stack socket
            # reports is compared; Error for a network or no address.
            def ip_of(address)
                ip = Networks.parsed(address)
                unless Networks.one?(ip)
                    raise Error.new(:address_network, address: address.to_s)
                end
                Networks.native(ip)
            rescue IPAddr::Error
                raise Error.new(:address_malformed, address: shown(address))
            end

            # `text` as a message can hold it: UTF-8, what is no text of
            # its encoding replaced.
            def shown(text)
                text.to_s.encode("UTF-8", invalid: :replace, undef: :replace)
            end
        end
    end
end
