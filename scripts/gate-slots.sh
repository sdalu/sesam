#!/bin/sh
# gate-slots.sh -- run a gate's jobs inside one budget the whole machine
# shares, so several sessions gating at once do not overload it
# usage: gate-slots.sh [-c] [-w WEIGHT] -- COMMAND [ARG]...
#        gate-slots.sh status
set -eu

# A gate's JOBS from the processor count is right for one gate and wrong
# for three: three sessions gating at once run three times the jobs, the
# waits sized for an idle machine run out, and each red that load causes
# costs a rerun. Every copy of this script on the machine draws from one
# pool of slots:
#
#   -w WEIGHT   slots this command takes (default 1); it runs with JOBS
#               set to WEIGHT, so a gate that reads JOBS runs that many
#               jobs. A browser job, bound by memory, is given more.
#   -c          the command decides a commit: while one waits, a command
#               without -c takes no slot, so the commit is served first
#   status      print the pool's size and who holds or waits for what
#
# Slots are taken all at once or not at all, under a lock: two gates each
# holding half the pool and waiting for the rest would wait for ever. A
# slot whose holder is no longer running is taken back.
#
# The pool is a directory every session reaches the same way:
# $GATE_SLOTS_DIR, default /tmp/gate-slots-<uid> (not $TMPDIR, which
# differs from session to session). Its size is $GATE_SLOTS, else the
# number in its `size` file, else the processor count. A WEIGHT larger
# than the pool is an error, not a silent clamp.
#
# The pool directory must be the user's own and not a symlink, or the
# script refuses it: on a shared /tmp, a directory another user made
# first would let them block every gate.
#
# Exit status: the command's; 2 usage, a weight the pool cannot hold, or
# a pool directory that is not the user's.
#
# POSIX sh. Project-agnostic: it names no project, path or tool.

die() { printf 'gate-slots: %s\n' "$1" >&2; exit 2; }

pool=${GATE_SLOTS_DIR:-/tmp/gate-slots-$(id -u)}
mkdir -p "$pool"
# a predictable path under /tmp: a directory someone else made first, or a
# symlink, would let them hold the lock every gate waits on
[ ! -L "$pool" ] && [ -n "$(find "$pool" -prune -user "$(id -u)")" ] ||
    die "pool $pool is a symlink or not owned by $(id -un); refusing it"
chmod 700 "$pool"

size() {
    if [ -n "${GATE_SLOTS:-}" ]; then n=$GATE_SLOTS
    elif [ -f "$pool/size" ]; then n=$(cat "$pool/size")
    else n=$(getconf NPROCESSORS_ONLN 2>/dev/null || echo 1)
    fi
    case $n in ''|*[!0-9]*|0) die "pool size is not a positive number: $n" ;; esac
    echo "$n"
}

alive() { [ -n "$1" ] && kill -0 "$1" 2>/dev/null; }

# lock / unlock: the pool's mutex, a directory, taken back from a dead
# holder, and from one that never wrote its pid (killed between the mkdir
# and the write): a pid-less mutex still there after about ten seconds is
# not a lock being taken, it is a lock nobody will release
lock() {
    tries=0
    while ! mkdir "$pool/mutex" 2>/dev/null; do
        h=$(cat "$pool/mutex/pid" 2>/dev/null || true)
        if [ -n "$h" ] && ! alive "$h"; then rm -rf "$pool/mutex"; tries=0; continue; fi
        if [ -z "$h" ]; then
            tries=$((tries + 1))
            if [ "$tries" -ge 50 ]; then rm -rf "$pool/mutex"; tries=0; continue; fi
        else
            tries=0
        fi
        sleep 0.2 2>/dev/null || sleep 1
    done
    echo $$ > "$pool/mutex/pid"
}
unlock() { rm -rf "$pool/mutex"; }

# held: the slots held by live holders; the dead ones' are removed
held() {
    t=0
    for f in "$pool"/hold.*; do
        [ -e "$f" ] || continue
        read -r p w < "$f" || { rm -f "$f"; continue; }
        if alive "$p"; then t=$((t + w)); else rm -f "$f"; fi
    done
    echo "$t"
}

commit_waiting() {  # is a live commit gate other than us waiting?
    for f in "$pool"/wait.c.*; do
        [ -e "$f" ] || continue
        p=${f##*.}
        [ "$p" = "$$" ] && continue
        if alive "$p"; then return 0; else rm -f "$f"; fi
    done
    return 1
}

cmd_status() {
    lock
    n=$(size) h=$(held)
    unlock
    printf 'pool %s: %s slots, %s held\n' "$pool" "$n" "$h"
    for f in "$pool"/hold.*; do
        [ -e "$f" ] || continue
        read -r p w < "$f"
        printf '  pid %s holds %s\n' "$p" "$w"
    done
    for f in "$pool"/wait.*; do
        [ -e "$f" ] || continue
        b=${f##*/}
        case $b in wait.c.*) k=commit ;; *) k=other ;; esac
        printf '  pid %s waits (%s)\n' "${b##*.}" "$k"
    done
}

cmd_run() {
    commit=0 weight=1
    while getopts cw: o; do
        case $o in
            c) commit=1 ;;
            w) weight=$OPTARG ;;
            *) die "usage: gate-slots.sh [-c] [-w WEIGHT] -- COMMAND [ARG]..." ;;
        esac
    done
    shift $((OPTIND - 1))
    [ $# -gt 0 ] || die "usage: gate-slots.sh [-c] [-w WEIGHT] -- COMMAND [ARG]..."
    case $weight in ''|*[!0-9]*|0) die "-w takes a positive number" ;; esac
    n=$(size)
    [ "$weight" -le "$n" ] || die "weight $weight is more than the pool's $n slots"

    if [ "$commit" = 1 ]; then w=$pool/wait.c.$$; else w=$pool/wait.o.$$; fi
    : > "$w"
    trap 'rm -f "$w" "$pool/hold.$$"' EXIT
    trap 'exit 1' INT TERM HUP
    said=0
    while :; do
        lock
        free=$(( n - $(held) ))
        if [ "$free" -ge "$weight" ] && { [ "$commit" = 1 ] || ! commit_waiting; }; then
            echo "$$ $weight" > "$pool/hold.$$"
            unlock
            break
        fi
        unlock
        if [ "$said" = 0 ]; then
            printf 'gate-slots: waiting for %s of %s slots\n' "$weight" "$n" >&2
            said=1
        fi
        sleep 1
    done
    rm -f "$w"
    # the command runs as our child, so the slots stay held until it ends
    if JOBS=$weight "$@"; then st=0; else st=$?; fi
    return "$st"
}

case ${1:-} in
    status) cmd_status ;;
    *)      cmd_run "$@" ;;
esac
