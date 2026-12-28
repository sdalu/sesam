# frozen_string_literal: true

require "sesam/web"

require_relative "mail"

# sesam's hooks: the notice, on the outbox once the change is kept.
class EmailChangeHooks < Sesam::Web::Hooks
    include EmailChangeMail

    def notify(_ctx, _name, kind, **data)
        case kind
        when :email_asked # while the link is unspent
            to = data[:current]
            text = "a change of address was asked from your account"
        when :email_changed
            to = data[:previous] # as this change replaced it
            text = "your address changed"
        end
        mail(to, text) if to # the notice
    end
end
