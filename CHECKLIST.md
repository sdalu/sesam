# Closing a round on sesam

## Gates

- [ ] `scripts/gate-run.sh run && scripts/gate-run.sh require` passes
  on the index before each commit: both stores and RuboCop side by
  side (.gate). Read a red run in the log it names; rerun only the
  failed tests, then the full gate once.
- [ ] Before a release: has the full gate passed under a test order
  other than the last one (minitest prints its seed; `TESTOPTS="--seed
  N" bundle exec rake` replays one)?
- [ ] `gh run list -R sdalu/sesam -L 1` shows the pushed commit's gate
  passed on GitHub.
- [ ] Does each application using sesam still pass its gate against
  this tree (in a worktree of it, its Gemfile's sesam pointed at this
  checkout by path, never committed so)? They pin sesam by commit;
  CLAUDE.local.md names them on this machine.

## Documents

- [ ] `README.md`: do its examples still run, do its lists and the
  known shortfalls match the code, and do its figures (who is calling,
  the proxies, the ceremony, an invitation's life) still draw what the
  code does? `tessella lint --fences --web --geometry README.md`.
- [ ] `examples/`: do the examples still run what README says? The
  gate boots each and walks its main path (test/examples_test.rb),
  and checks every README sample a paragraph says an example runs
  against it; a new example gets its walk there.
- [ ] `DESIGN.md`: did this round change a reason it gives, or make a
  choice it should record?

## Release

- [ ] Does `Sesam::VERSION` in `lib/sesam/version.rb` move with this
  round? It is the one place the release number is written. The
  owner makes every tag: propose the number, do not tag.
