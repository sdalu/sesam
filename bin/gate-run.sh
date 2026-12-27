#!/bin/sh
# gate-run.sh -- run a project's gate on the tree a commit will hold, and
# keep the record that says it ran
# usage: gate-run.sh run [-p] [-f] [-s STEP]...
#        gate-run.sh require [-s STEP]... [TREE]
#        gate-run.sh last
set -eu

# A verdict belongs to a tree. A gate run in the working copy also reads
# unstaged edits and untracked files, so the tree it would be filed under
# never ran. `run` therefore exports what the index holds into a scratch
# worktree, runs the gate there, and files the verdict under that tree's
# id, the gate, and an environment key:
#
#   run                     a full run of the index, of the steps in .gate
#                           (one shell command per line, '#' comments),
#                           which the tree itself holds
#   run -s 'make check'     the same with steps given here instead; their
#                           verdict is filed under a hash of their text,
#                           so a different gate never takes it
#   run -p [-s STEP]...     a partial run, in the working copy: the edit
#                           loop's, recorded in the runs, never a verdict
#   require [-s STEP]... [TREE]
#                           exit 0 only when TREE (default: the index's)
#                           has a green full run of the same gate in this
#                           environment; the commit waits on it:
#                             gate-run.sh run && gate-run.sh require &&
#                             git commit -F msg
#   last                    print the last run's line
#
# The steps run in order, every one of them, even after a failure: one red
# run shows every failure. Each step's whole output goes to the run's log;
# the terminal gets one line per step and a last line naming the log, and
# for each failed step the command that reruns it alone. Read the log;
# never rerun the gate to see what it said.
#
# The environment key is `uname -srm` plus the output of every command in
# the tree's .gate-env (one per line, '#' comments), run at the top: the
# versions of the interpreters, compilers and tools the gate calls. A tool
# left out of the key is how two machines share a verdict they should not.
#
# A tree already green under the same gate and environment is not run
# again (-f forces a run). A second full run of the same key while one is
# running waits for it: after a green it takes that verdict, after a red
# it runs its own.
#
# Ignored inputs the gate needs but the commit does not hold (a vendored
# bundle) are listed in .worktreeinclude, one path per line; each is
# linked into the export, read-only by intent. Anything else outside the
# index is absent there, and a gate that needed it fails there.
#
# The record, under $(git rev-parse --git-common-dir)/gate/, is shared by
# every worktree:
#   runs           one tab-separated line per run: date, tree, env key,
#                  gate key, full|partial, green|red, wall seconds, seconds
#                  to the first failed step (- if none), JOBS, log path,
#                  each step's seconds (N=secs, comma-separated)
#   verdicts       TREE ENV GATE green DATE, written only by a full run
#   log/           one log per run
#
# Exit status: 0 green; 1 red, or require found no green; 2 usage, no
# gate given, no repository or commit to export from, or a directory
# the enclosing repository ignores.
#
# POSIX sh, git, awk. Project-agnostic: it names no project, path or tool.

die() { printf 'gate-run: %s\n' "$1" >&2; exit 2; }
now() { date +%s; }
uncomment() { sed -e 's/#.*//' -e '/^[[:space:]]*$/d'; }

top=$(git rev-parse --show-toplevel 2>/dev/null) || die "not in a git repository"
# a directory the enclosing repository ignores is not that repository's
# project (a tree kept inside another one's ignored path): counting,
# exporting or recording there would act on the wrong repository
! git check-ignore -q . || die "$(pwd) is ignored by the repository at $top; not its project"
common=$(git rev-parse --git-common-dir)
case $common in /*) ;; *) common=$(CDPATH='' cd -- "$common" && pwd) ;; esac
store=$common/gate
mkdir -p "$store/log" "$store/lock"
touch "$store/runs" "$store/verdicts"
steps=$store/.steps.$$
lock='' export=''

cleanup() {
    if [ -n "$export" ]; then
        git -C "$top" worktree remove --force "$export" 2>/dev/null ||
            rm -rf "$export"
        git -C "$top" worktree prune
    fi
    [ -z "$lock" ] || rm -rf "$lock"
    rm -f "$steps"
}
trap cleanup EXIT
trap 'exit 1' INT TERM HUP

envkey() {  # TREE: the environment its .gate-env names, as a key
    {
        uname -srm
        if git cat-file -e "$1:.gate-env" 2>/dev/null; then
            git cat-file blob "$1:.gate-env" | uncomment |
            while IFS= read -r c; do
                printf '%s\n' "$c"
                (cd "$top" && sh -c "$c" 2>&1) || printf 'exit %s\n' "$?"
            done
        fi
    } | git hash-object --stdin | cut -c1-12
}

# steps_for TREE GIVEN: fill $steps, print the gate key: "gate" for the
# tree's own .gate, a hash of the text for steps given on the line
steps_for() {
    if [ "$2" = 1 ]; then
        git hash-object "$steps" | cut -c1-12
    elif git cat-file -e "$1:.gate" 2>/dev/null; then
        git cat-file blob "$1:.gate" | uncomment > "$steps"
        printf 'gate\n'
    else
        die "no -s STEP given and no .gate in the tree"
    fi
}

green_for() {  # TREE ENV GATE: is there a green verdict?
    awk -v t="$1" -v e="$2" -v g="$3" \
        '$1 == t && $2 == e && $3 == g && $4 == "green" { f = 1 }
         END { exit !f }' "$store/verdicts"
}

options() {  # parse -p -f -s into partial, force, given and $steps
    partial=0 force=0 given=0
    : > "$steps"
    OPTIND=1
    while getopts pfs: o; do
        case $o in
            p) partial=1 ;;
            f) force=1 ;;
            s) printf '%s\n' "$OPTARG" >> "$steps"; given=1 ;;
            *) die "usage: gate-run.sh run [-p] [-f] [-s STEP]... | require [-s STEP]... [TREE]" ;;
        esac
    done
}

cmd_require() {
    options "$@"; shift $((OPTIND - 1))
    tree=${1:-$(git write-tree)}
    gate=$(steps_for "$tree" "$given")
    env=$(envkey "$tree")
    if green_for "$tree" "$env" "$gate"; then
        printf 'gate-run: tree %s is green (gate %s, env %s)\n' "$tree" "$gate" "$env"
        return 0
    fi
    printf 'gate-run: no green full run of tree %s (gate %s, env %s)\n' \
        "$tree" "$gate" "$env"
    return 1
}

cmd_run() {
    options "$@"
    tree=$(git write-tree)
    gate=$(steps_for "$tree" "$given")
    env=$(envkey "$tree")
    if [ "$partial" = 1 ]; then
        kind=partial dir=$top
    else
        kind=full
        git rev-parse -q --verify HEAD >/dev/null || die "no commit to export from"
        # single flight: one run per tree, gate and environment at a time
        lock=$store/lock/$tree-$gate-$env
        waited=0
        while ! mkdir "$lock" 2>/dev/null; do
            pid=$(cat "$lock/pid" 2>/dev/null || true)
            if [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; then
                rm -rf "$lock"; continue        # its owner is gone
            fi
            if [ "$waited" = 0 ]; then
                printf 'gate-run: tree %s is being gated (pid %s); waiting\n' \
                    "$tree" "${pid:-?}"
                waited=1
            fi
            sleep 1
        done
        echo $$ > "$lock/pid"
        if [ "$force" = 0 ] && green_for "$tree" "$env" "$gate"; then
            printf 'gate-run: tree %s already green (gate %s, env %s); not run again\n' \
                "$tree" "$gate" "$env"
            return 0
        fi
        dir=$(mktemp -d "${TMPDIR:-/tmp}/gate.XXXXXX")
        rmdir "$dir"
        git -C "$top" worktree add -q --detach --no-checkout "$dir" HEAD
        export=$dir
        git -C "$dir" read-tree "$tree"
        git -C "$dir" checkout-index -a
        if [ -f "$top/.worktreeinclude" ]; then
            uncomment < "$top/.worktreeinclude" |
            while IFS= read -r p; do
                p=${p%/}; p=${p#/}
                [ -e "$top/$p" ] || continue
                mkdir -p "$dir/$(dirname -- "$p")"
                [ -e "$dir/$p" ] || ln -s "$top/$p" "$dir/$p"
            done
        fi
    fi

    log=$store/log/$(date +%Y%m%dT%H%M%S)-$kind-$(printf '%s' "$tree" | cut -c1-12)-$$.log
    : > "$log"
    start=$(now) first=- status=green times='' failed=''
    i=0
    while IFS= read -r step; do
        i=$((i + 1))
        s0=$(now)
        printf '=== step %s: %s\n' "$i" "$step" >> "$log"
        if (cd "$dir" && sh -c "$step") >> "$log" 2>&1 < /dev/null; then
            r=ok
        else
            r=FAIL
        fi
        s1=$(now)
        printf '=== step %s: %s in %ss\n' "$i" "$r" $((s1 - s0)) >> "$log"
        printf '  %-4s %s (%ss)\n' "$r" "$step" $((s1 - s0))
        times=${times:+$times,}$i=$((s1 - s0))
        if [ "$r" = FAIL ]; then
            status=red
            [ "$first" != - ] || first=$((s1 - start))
            failed="$failed$step
"
        fi
    done < "$steps"
    wall=$(( $(now) - start ))

    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$(date +%Y-%m-%dT%H:%M:%S)" "$tree" "$env" "$gate" "$kind" "$status" \
        "$wall" "$first" "${JOBS:--}" "$log" "$times" >> "$store/runs"
    if [ "$kind" = full ] && [ "$status" = green ]; then
        printf '%s %s %s green %s\n' "$tree" "$env" "$gate" \
            "$(date +%Y-%m-%dT%H:%M:%S)" >> "$store/verdicts"
    fi

    printf '%s' "$failed" | while IFS= read -r f; do
        printf '  rerun alone: %s\n' "$f"
    done
    printf 'gate-run: %s %s, tree %s, gate %s, env %s, %ss, log %s\n' \
        "$kind" "$status" "$tree" "$gate" "$env" "$wall" "$log"
    [ "$status" = green ]
}

[ $# -gt 0 ] || die "usage: gate-run.sh run|require|last ..."
sub=$1; shift
case $sub in
    run)     cmd_run "$@" ;;
    require) cmd_require "$@" ;;
    last)    tail -n 1 "$store/runs" ;;
    *)       die "unknown command: $sub" ;;
esac
