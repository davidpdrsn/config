# Time limits, locks and stopping, so nothing hangs and nothing is left running.

# Runs a command in a process group of its own for so many seconds at most. Passes a signal on to all of the group.
# macOS has no timeout command.
limited() {
    local seconds="$1" status=0
    shift
    /usr/bin/perl -e '
        my ($seconds, @command) = @ARGV;
        my ($child, $late);
        $SIG{$_} = sub { kill $_[0], -$child if $child } for qw(INT TERM HUP);
        $SIG{ALRM} = sub { kill($late++ ? "KILL" : "INT", -$child); alarm 15 };
        $child = fork // die "fork: $!";
        if (!$child) {
            setpgrp;
            $SIG{$_} = "DEFAULT" for qw(INT TERM HUP ALRM);
            exec @command or exit 127;
        }
        setpgrp $child, $child;
        alarm $seconds;
        1 while waitpid($child, 0) == -1 && $!{EINTR};
        exit($late ? 124 : $? & 127 ? 128 + ($? & 127) : $? >> 8);
    ' "$seconds" "$@" || status=$?
    ((status != 124)) || echo "ios-sim: \"${*:1:4}\" took longer than ${seconds}s and was stopped" >&2
    return "$status"
}

simctl() {
    local seconds="$1"
    shift
    limited "$seconds" xcrun simctl "$@"
}

# Runs a command while it holds a lock that every checkout on the Mac shares. The kernel lets go of the lock when the
# command ends, however it ends.
with_lock() {
    local name="$1" seconds="$2"
    shift 2
    (
        exec 9>"$shared/$name.lock"
        lockf -s -t 0 9 || {
            echo "ios-sim: waiting for the $name of another checkout" >&2
            lockf -s -t "$seconds" 9 || fail "another checkout's $name still held $shared/$name.lock after ${seconds}s"
        }
        "$@"
    )
}

# Bash would only handle a signal once the running command has ended, so the work runs in a process group beside it.
ending_what_it_starts_when_stopped() {
    local job status=0
    set -m
    "$@" </dev/null &
    job=$!
    set +m
    trap 'trap "" INT TERM HUP; kill -TERM -- "-$job" 2>/dev/null; wait "$job"; exit 143' INT TERM HUP
    wait "$job" || status=$?
    exit "$status"
}
