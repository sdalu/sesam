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
            # How long an invitation opens unless told: for a user with a
            # way in already, who asks for it now, a day; a first one,
            # Users::INVITE_FOR.
            ESTABLISHED = 86_400

            UNITS = { "m" => 60, "h" => 3600, "d" => 86_400,
                      "w" => 604_800 }.freeze
            DURATION = /\A(?:\d+[mhdw])+\z/

            private

            def add(call)
                invited(call) { it.add(call.name) }
            end

            def invite(call)
                invited(call) { it.found!(call.name) }
            end

            def uninvite(call)
                gone = change(call) do |name|
                    count = users(call.store).uninvite(name)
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
            # closed, an interrupt).
            def invited(call, &)
                seconds = duration(call.options[:for])
                made, token = change(call) { made(call, seconds, &) }
                undo = -> { withdrawn(call, made.name, token) }
                to = shown_or(undo) { handed(call, made) }
                return said(made, to) if to
                shown_or(undo) { said(made, nil) }
            end

            def made(call, seconds)
                users = users(call.store)
                name = yield(users)
                seconds ||= lasting(call.store, name)
                expires = Time.now + seconds
                token = users.invite(name, seconds:)
                [Invitation.new(name:, expires:,
                                link: link(token, call.options)), token]
            end

            # What `made` was handed to, nil where its link is to be
            # printed. An answer of another kind (a mail's object, which
            # holds the link) says nothing of who has it.
            def handed(call, made)
                return if call.options[:print]
                to = deliver(made, call.store) or return
                return to if to == true || to.is_a?(String)
                raise Error, "deliver answered a #{to.class}, not an " \
                             "address nor true"
            rescue StandardError => e
                raise Error, "#{made.name}'s invitation was not handed over " \
                             "(#{e.message}), and is withdrawn: invite them " \
                             "again, or --print its link"
            end

            # Told as an invitation withdrawn; withdrawn all the same
            # where the application refuses to be told.
            def withdrawn(call, name, token)
                withdraw = -> { users(call.store).withdraw_invitation(token) }
                told_or(withdraw) do
                    change(call, name, command: "uninvite") { withdraw.call }
                end
            end

            def said(made, to)
                handed = to ? { handed: to } : { link: made.link }
                report({ user: made.name, **handed,
                         expires_at: made.expires }) do |view|
                    to ? sent(view, made, to) : to_send(view, made)
                end
            end

            def sent(view, made, to)
                whom = " to #{view.plain(to)}" if to != true
                "#{made.name}'s invitation sent#{whom}, " \
                    "open until #{view.moment(made.expires)}"
            end

            def to_send(view, made)
                ["#{made.name}'s invitation, open until " \
                 "#{view.moment(made.expires)}. It works once; send it " \
                 "yourself:", view.paint(made.link, :secret)]
            end

            def lasting(store, name)
                established = users(store).password?(name) ||
                              passkeys(store).of(name).any?
                established ? ESTABLISHED : Users::INVITE_FOR
            end

            # The seconds of "90m", "2h30m", "3d", "1w"; nil for none.
            def duration(text)
                return if text.nil?
                seconds = text.scan(/(\d+)([mhdw])/).sum do |count, unit|
                    Integer(count, 10) * UNITS.fetch(unit)
                end
                return seconds if DURATION.match?(text) && seconds.positive?
                raise Usage, "--for: a duration such as 90m, 2h, 3d or 1w, " \
                             "not #{text}"
            end
        end
    end
end
