# frozen_string_literal: true

# The mail, printed here: the application's routes send it, and its
# hooks.
module EmailChangeMail
    private

    def mail(to, text) = puts("mail to #{to}: #{text}")
end
