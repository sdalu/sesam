# frozen_string_literal: true

module Sesam
    class CLI
        # An invitation made, as #deliver is given it: whose, the link
        # the application says it is, and when it lapses.
        Invitation = Data.define(:name, :link, :expires)

        # Users invited: the invitation kept first, then handed over, no
        # lock held while a mail server takes its time; one not handed
        # over is withdrawn, so that no link nobody holds stays open.
        module Invitations
            # How long an invitation opens for a user with a way in
            # already, unless told (CLI#invite_for): a day.
            ESTABLISHED = 86_400

            UNITS = { "m" => 60, "h" => 3600, "d" => 86_400,
                      "w" => 604_800 }.freeze
            DURATION = /\A(?:\d+[mhdw])+\z/

            # The minutes of "1h30", which may go without their "m".
            MINUTES = /(?<=\dh)[0-5]\d\z/

            private

            def add(call)
                invited(call, undo: unadding) do |users|
                    users.add(call.name, now: @clock.now)
                end
            end

            def invite(call)
                invited(call) { it.found!(call.name) }
            end

            def uninvite(call)
                gone = change(call) do |name|
                    count = users(call.store).uninvite(name, now: @clock.now)
                    count.zero? ? Telling::NOTHING : count
                end
                gone = 0 if gone.equal?(Telling::NOTHING)
                report({ user: call.name, withdrawn: gone }) do
                    next "#{call.name} had no open invitation" if gone.zero?
                    "#{call.name}'s invitation withdrawn"
                end
            end

            # The invitation of the user the block answers, given Users,
            # all in one change; then handed over, or its link printed.
            # Withdrawn where it was neither (a mail refused, an output
            # closed, an interrupt), as the method `undo` does it.
            def invited(call, undo: :withdrawn, &)
                held = @undone = nil
                to = shown_or(-> { __send__(undo, call, *held) if held }) do
                    change(call) { held = made(call, &) }
                    offered(call, held.first)
                end
            rescue Kept, Unsaid => e
                not_handed!(held.first.name, e.why)
            else
                said(held.first, to) if to
            end

            def made(call)
                asked = duration(call.options[:for])
                users = users(call.store)
                name = yield(users)
                seconds = asked || lasting(call.store, name)
                now = @clock.now
                token = users.invite(name, seconds:, now:)
                [Invitation.new(name:, link: link_of(token, call),
                                expires: now + seconds), token]
            end

            def link_of(token, call)
                link = link(token, call.options).to_s
                return link unless link.strip.empty?
                raise Error, "link answered nothing: no invitation made"
            end

            def lasting(store, name)
                established = users(store).password?(name) ||
                              passkeys(store).of(name).any?
                seconds = invite_for(established)
                return seconds if seconds.is_a?(Integer) && seconds.positive?
                raise Error, "invite_for answered #{seconds.inspect}, not a " \
                             "number of seconds: no invitation made"
            end

            # The seconds of "90m", "1h30", "2h30m", "3d", "1w"; nil for
            # none.
            def duration(text)
                return if text.nil?
                whole = text.sub(MINUTES) { "#{it}m" }
                seconds = whole.scan(/(\d+)([mhdw])/).sum do |count, unit|
                    Integer(count, 10) * UNITS.fetch(unit)
                end
                return seconds if DURATION.match?(whole) && seconds.positive?
                raise Usage, "--for: a duration such as 90m, 2h, 3d or 1w, " \
                             "not #{text}"
            end
        end
    end
end
