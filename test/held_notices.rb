# frozen_string_literal: true

# The notices (sesam_notify) held back from the application's outbox,
# as a busy worker would hold them, to be run later in their order;
# every other event delivered.
module HeldNotices
    def held_back
        box = app.settings.sesam.outbox
        held = []
        real = box.method(:deliver)
        box.define_singleton_method(:deliver) do |event|
            next held << event.work if event.kind == :notify
            real.call(event)
        end
        held
    end
end
