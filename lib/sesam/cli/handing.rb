# frozen_string_literal: true

module Sesam
    class CLI
        # An invitation kept, handed over by the application or its link
        # printed; withdrawn where it was neither.
        module Handing
            private

            # What `made` was handed to; nil once its link is said instead.
            def offered(call, made) = handed(call, made) || said(made, nil)

            # What `made` was handed to, nil where its link is to be
            # printed. An answer of another kind (a mail's object, which
            # holds the link) says nothing of who has it.
            def handed(call, made)
                return if call.options[:print]
                to = deliver(made, call.store)
                whom!(to) unless to.nil?
            rescue StandardError => e
                raise Unsaid, said_of(e)
            end

            def whom!(to)
                return to if to == true
                named = to.is_a?(String)
                return to if named && !to.strip.empty?
                what = named ? "an empty address" : "a #{to.class}"
                what = "false" if to == false
                raise Error, "deliver answered #{what}, not an address " \
                             "nor true"
            end

            def not_handed!(name, why)
                done = "is withdrawn: invite"
                done = "they are removed: add" if @unadded
                gone = unless_left(", and #{done} them again, or --print " \
                                   "its link")
                raise Error, "#{name}'s invitation was not handed over " \
                             "(#{why})#{gone}"
            end

            # Told as an invitation withdrawn, unless another issued
            # meanwhile withdrew it.
            def withdrawn(call, made, token)
                taken_back(call, made.name, command: "uninvite") do
                    gone = users(call.store).withdraw_invitation(token)
                    gone.zero? ? Telling::NOTHING : gone
                end
            end

            # The user just added gone with their invitation; it alone, and
            # nothing told, where it was spent or replaced meanwhile.
            def unadded(call, made, token)
                taken_back(call, made.name, command: "remove") do |name|
                    @unadded = false
                    @unadded = users(call.store).remove_invited(name, token)
                    @unadded || Telling::NOTHING
                end
            end

            # What undoes a user added whose invitation reached no one,
            # as the application says (CLI#undelivered).
            def unadding
                undos = { keep: :withdrawn, remove: :unadded }
                undos.fetch(undelivered) do |given|
                    raise Error, "undelivered answered #{given.inspect}, not " \
                                 ":keep nor :remove"
                end
            end

            # nil, once said.
            def said(made, to)
                handed = to ? { handed: to } : { link: made.link }
                report({ user: made.name, **handed,
                         expires_at: made.expires }) do |view|
                    to ? sent(view, made, to) : to_send(view, made)
                end
                nil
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
        end
    end
end
