# Closing a round on sesam

## Gates

- [ ] `bundle exec rake` passes: tests, then RuboCop.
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
- [ ] `DESIGN.md`: did this round change a reason it gives, or make a
  choice it should record?

## Release

- [ ] Does `Sesam::VERSION` in `lib/sesam/version.rb` move with this
  round? It is the one place the release number is written. The
  owner makes every tag: propose the number, do not tag.
