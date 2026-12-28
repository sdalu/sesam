# Closing a round on sesam

## Gates

- [ ] `scripts/gate-run.sh run && scripts/gate-run.sh require` passes
  on the index before each commit: both stores and RuboCop side by
  side (.gate). Read a red run in the log it names; rerun only the
  failed tests, then the full gate once.
- [ ] Before a release: has the full gate passed under a test order
  other than the last one (minitest prints its seed;
  `TESTOPTS="--seed=N" bundle exec rake` replays one)?
- [ ] `gh run list -R sdalu/sesam -L 1` shows the pushed commit's gate
  passed on GitHub.

## Documents

- [ ] `README.md` and `docs/*.md`: do their examples still run, do
  their lists and the known shortfalls match the code, and do their
  figures (who is calling, the proxies, the ceremony, an invitation's
  life) still draw what the code does? `tessella lint --fences --web
  --geometry README.md docs/*.md`, and every link between them
  resolves.
- [ ] `examples/`: do the examples still run what README says? The
  gate boots each and walks its main path (test/examples_test.rb),
  and checks every README or docs/ sample a paragraph says an example
  runs against it; a new example gets its walk there.
- [ ] `DESIGN.md`: did this round change a reason it gives, or make a
  choice it should record?

## Release

- [ ] Does `Sesam::VERSION` in `lib/sesam/version.rb` move with this
  round? It is the one place the release number is written. The
  owner makes every tag: propose the number, do not tag.
- [ ] Do the release notes name every breaking change since the last
  tag, read off the log since that tag, each with what an application
  moving its pin changes? An application adapts when it moves its
  pin, from the notes.
