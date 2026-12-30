# frozen_string_literal: true

module Sesam
    class CLI
        # An invitation kept, handed over by the application or its link
        # printed; withdrawn where it was neither.
        module Handing
            # What is said of an invitation not handed over, by what its
            # undoing did (@undone): nothing, where it was no longer there.
            UNDONE = {
                withdrawn: ", and is withdrawn: invite them again, or " \
                           "--print its link",
                removed: ", and they are removed: add them again, or " \
                         "--print its link",
                nil => "; it was spent, replaced or withdrawn meanwhile: " \
                       "show says what they have"
            }.freeze
            private_constant :UNDONE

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
                gone = unless_left(UNDONE.fetch(@undone))
                raise Error, "#{name}'s invitation was not handed over " \
                             "(#{why})#{gone}"
            end

            # Told as an invitation withdrawn, unless another issued
            # meanwhile withdrew it.
            def withdrawn(call, made, token)
                taken_back(call, made.name, command: "uninvite") do
                    undone_as(:withdrawn) do
                        users(call.store).withdraw_invitation(token) == 1
                    end
                end
            end

            # The user just added gone with their invitation; it alone, and
            # nothing told, where it was spent or replaced meanwhile.
            def unadded(call, made, token)
                taken_back(call, made.name, command: "remove") do |name|
                    undone_as(:removed) do
                        users(call.store).remove_invited(name, token)
                    end
                end
            end

            # An undoing's value: `what`, noted, where the block did it.
            def undone_as(what)
                @undone = nil
                yield ? @undone = what : Telling::NOTHING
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
