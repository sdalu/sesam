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

Every count sesam keeps is in memory unless told otherwise, in two
counters the settings hold:
`throttle` (a quarter of an hour's window unless given) counts failed
sign-ins by name and address and by address, refused passkey sign-ins
and sign-in challenges by address, failed second proofs and
confirmations, invitation lookups, links asked by address and mailed by
name and address, codes sent by name and a code's guesses;
`recovery_daily` (a day's, never the `throttle` itself: it needs its own
counter) counts the links mailed a name, by name and the address asking
and by name alone. A restart forgets them all, and each process counts
apart, so N workers (puma's `workers N`) multiply every limit by N unless
they share the counts ([Several processes](#several-processes)).
Either setting takes any object answering `attempt!`, `release!`,
`retry_in`, `clear!` and `clear_prefix!` as `Sesam::Throttle` does. A
mailed code is the exception that does not wait on them: its last guess
spends its token in the store.

## Several processes

An application served by several processes of one machine (puma's
`workers N`) gives each counter a file they share, and a key's limit is
then one for them all:

```ruby
Sesam::Settings.new(
    throttle: Sesam::SharedThrottle.new("/var/db/app/throttle", window: 900),
    recovery_daily: Sesam::SharedThrottle.new("/var/db/app/recovery",
                                              window: 86_400),
    # ...
)
```

It is the same whether the workers load the application themselves or are
forked once it is loaded. On Sequel, the boot's connection is closed
before they fork ([Under a server that
forks](users.md#under-a-server-that-forks)).

- The file is made where there is none, readable by its owner alone: it
  holds the names and the addresses tried. Its directory is one that
  exists and that only the application writes, never `/tmp`, and every
  process runs as the same user.
- The path is absolute, in a directory every release of the application
  shares: one within a release's own directory counts apart from the
  release before, and is gone with it.
- A file for each counter: one of another window, or that is no such
  file, is a `Sesam::Error`, and left as it is. To change a window,
  delete the file with the application stopped.
- It outlives a restart of the application, whose counts are then not
  forgotten. Deleting it forgets them all, and costs nothing else: it
  needs no backup.
- A file that cannot be written (a disk full) raises what the system
  says, so that the sign-ins counted fail, rather than going on
  uncounted.
- It counts for one machine alone: the moments are its clock's. Never on
  a directory several machines share: an application served by several
  gives a counter of its own, kept where they all reach.

