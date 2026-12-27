# frozen_string_literal: true

require "securerandom"
require "uri"

require "sinatra/base"

require "sesam/sequel"
require "sesam/web"

# An application that keeps its users' mail addresses itself (the
# table `emails`, beside sesam's) and lets a user change theirs: the
# change confirmed as a password change is (sesam_confirm!'s block, a
# change of :email_asked told and withdrawing the recovery links as
# sesam's are, the address asked and its revision kept in the
# confirmation's transaction, the current address told to the change
# (sesam_tell(current:)) and warned by sesam_notify once that is kept,
# while the link is unspent), a token of the application's own
# purpose mailed to the new address once that is kept, and spent
# (sesam_spend!'s block, a change of :email_changed, which withdraws
# the recovery links asked since, mailed to the old address) to set
# it, only where its revision is still the newest asked; the old
# address, told to the change (sesam_tell(previous:)), mailed by
# sesam_notify once that is kept.
class EmailChangeApp < Sinatra::Base
    register Sesam::Web

    before do
        sesam_same_origin!
        sesam_admit! unless sesam_open?
    end

    # The mail, printed here.
    helpers do
        def mail(to, text) = puts("mail to #{to}: #{text}")
    end

    put("/me/email") do
        body = sesam_body
        address = body["email"].to_s
        mailable = URI::MailTo::EMAIL_REGEXP.match?(address) &&
                   !address.match?(/[[:cntrl:]]/) # no header written
        sesam_refuse(422, :change_refused, "email") unless mailable
        waited = settings.sesam.throttle.attempt!("email:#{sesam_who}", 3)
        sesam_refuse(429, :too_many_tries, seconds: waited) if waited
        revision = SecureRandom.hex(8) # the newest asked wins
        name = sesam_confirm!(body, # sesam_confirm_by's
                              kind: :email_asked) do |user, store|
            row = store.db[:emails].where(user:) # the application's table
            sesam_tell(current: row.get(:address)) # for the notice
            row.update(pending: revision, pending_address: address)
        end
        token = sesam_token("email", name, data: revision) # once kept
        mail(address, "https://app.example.org/email##{token}") # the app's
        status 202
    end

    post("/email/confirm") do
        address = nil
        sesam_spend!("email", sesam_body["token"],
                     kind: :email_changed) do |store, token|
            row = store.db[:emails].where(user: token.user)
            old = row.get(:address) # the address replaced
            set = row.where(pending: token.data) # still the newest
                     .update(address: Sequel[:pending_address],
                             pending: nil, pending_address: nil)
            sesam_refuse(409, :change_conflict) unless set == 1
            sesam_tell(previous: old) # for the notice
            address = row.get(:address)
        end
        sesam_answer({ email: address })
    end

    # The notice, on the outbox once the change is kept.
    def sesam_notify(_name, kind, **data)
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
