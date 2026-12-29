# Counting failures

Back to the [README](../README.md).

```ruby
throttle = Sesam::Throttle.new(window: 900)
throttle.failed!("try:alice@192.0.2.7")
throttle.blocked?("try:alice@192.0.2.7", 5)  # => false until 5
throttle.clear!("try:alice@192.0.2.7")
throttle.clear_prefix!("try:alice@")         # alice, from everywhere

now = Sesam::Throttle.now                 # the monotonic clock's
throttle.attempt!("try:alice@192.0.2.7", 5, now:)  # nil: counted
throttle.release!("try:alice@192.0.2.7", now)      # it held: taken back
```

`attempt!` counts a try before it is checked, in one step under the
throttle's lock, and answers the seconds to wait instead where the key
is at its limit, counting nothing: tries made at once are let through
the limit at most. sesam's routes count each try so, and take it back
once it held. A moment (`now:`) is the monotonic clock's
(`Sesam::Throttle.now`, the default), not the wall's: a clock stepped
back or ahead neither stretches a count nor wipes it. `window:` is
seconds, a real, finite number above 0 (an `ArgumentError` else): one
of 0 or less would count nothing, and no limit would hold.

Every count sesam keeps is in memory, in two counters the settings hold:
`throttle` (a quarter of an hour's window unless given) counts failed
sign-ins by name and address and by address, refused passkey sign-ins
and sign-in challenges by address, failed second proofs and
confirmations, invitation lookups, links asked by address and mailed by
name and address, codes sent by name and a code's guesses;
`recovery_daily` (a day's, never the `throttle` itself: it needs its own
counter) counts the links mailed a name, by name and the address asking
and by name alone. A restart forgets them all, and each process counts
apart, so N workers (puma's `workers N`) multiply every limit by N; on
Sequel they also want the boot's connection closed before they fork
([Under a server that forks](users.md#under-a-server-that-forks)).
Either setting takes any object answering `attempt!`, `release!`,
`retry_in`, `clear!` and `clear_prefix!` as `Sesam::Throttle` does, so
processes may share one. A mailed code is the exception that does not
wait on them: its last guess spends its token in the store.

