# frozen_string_literal: true

require "securerandom"
require "uri"

require "sinatra/base"

require "sesam/sequel"
require "sesam/web"

# An application that keeps its users' mail addresses itself (the
# table `emails`, beside sesam's) and lets a user change theirs: the
# change confirmed as a password change is (sesam_confirm!'s block, a
# change of :email_changed told and withdrawing the recovery links as
# sesam's are, the address asked and its revision kept in the
# confirmation's transaction), a token of the application's own
# purpose mailed to the new address once that is kept, and spent
# (sesam_spend!'s block) to set it, only where its revision is still
# the newest asked, the recovery links asked since, mailed to the old
# address, withdrawn.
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
                              purpose: :email_changed) do |user, store|
            store.db[:emails].where(user:) # the application's table
                 .update(pending: revision, pending_address: address)
        end
        token = sesam_token("email", name, data: revision) # once kept
        mail(address, "https://app.example.org/email##{token}") # the app's
        status 202
    end

    post("/email/confirm") do
        old = address = nil
        sesam_spend!("email", sesam_body["token"]) do |store, token|
            row = store.db[:emails].where(user: token.user)
            old = row.get(:address)
            set = row.where(pending: token.data) # still the newest
                     .update(address: Sequel[:pending_address],
                             pending: nil, pending_address: nil)
            sesam_refuse(409, :change_conflict) unless set == 1
            address = row.get(:address)
            settings.sesam.users_in(store).recovery_withdrawn!(token.user)
        end
        mail(old, "your address changed") if old # the notice
        sesam_answer({ email: address })
    end
end
