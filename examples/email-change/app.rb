# frozen_string_literal: true

require "securerandom"
require "uri"

require "sinatra/base"

require "sesam/sequel"
require "sesam/web/sinatra_extension"

require_relative "mail"

# An application that keeps its users' mail addresses itself (the
# table `emails`, beside sesam's) and lets a user change theirs: the
# change confirmed as a password change is (sesam.confirm!'s block, a
# change of :email_asked told and withdrawing the recovery links as
# sesam's are, the address asked and its revision kept in the
# confirmation's transaction, the current address told to the change
# (sesam.tell(current:)) and warned by the notify hook once that is
# kept, while the link is unspent), a token of the application's own
# purpose mailed to the new address once that is kept, and spent
# (sesam.spend!'s block, a change of :email_changed, which withdraws
# the recovery links asked since, mailed to the old address) to set
# it, only where its revision is still the newest asked; the old
# address, told to the change (sesam.tell(previous:)), mailed by
# the notify hook once that is kept (EmailChangeHooks, hooks.rb).
class EmailChangeApp < Sinatra::Base
    include EmailChangeMail

    register Sesam::Web::SinatraExtension
    # sesam refuses cross-site writes; JsonCsrf would hide its 403.
    set :protection, except: :json_csrf

    put("/me/email") do
        body = sesam.body
        address = body["email"].to_s
        mailable = URI::MailTo::EMAIL_REGEXP.match?(address) &&
                   !address.match?(/[[:cntrl:]]/) # no header written
        sesam.refuse(422, :change_refused, "email") unless mailable
        waited = sesam.settings.throttle.attempt!("email:#{sesam.who}", 3)
        sesam.refuse(429, :too_many_tries, seconds: waited) if waited
        revision = SecureRandom.hex(8) # the newest asked wins
        name = sesam.confirm!(body, # the confirm_by hook's
                              kind: :email_asked) do |user, store|
            emails = store.db[:emails] # the application's table
            row = emails.where(user:)
            emails.insert(user:) if row.empty? # an invited user's first
            sesam.tell(current: row.get(:address)) # for the notice
            row.update(pending: revision, pending_address: address)
        end
        token = sesam.token("email", name, data: revision) # once kept
        mail(address, "#{settings.base_url}/email##{token}") # config.ru's
        status 202
    end

    post("/email/confirm") do
        address = nil
        sesam.spend!("email", sesam.body["token"],
                     kind: :email_changed) do |store, token|
            row = store.db[:emails].where(user: token.user)
            old = row.get(:address) # the address replaced
            set = row.where(pending: token.data) # still the newest
                     .update(address: Sequel[:pending_address],
                             pending: nil, pending_address: nil)
            sesam.refuse(409, :change_conflict) unless set == 1
            sesam.tell(previous: old) # for the notice
            address = row.get(:address)
        end
        sesam.answer({ email: address })
    end
end
