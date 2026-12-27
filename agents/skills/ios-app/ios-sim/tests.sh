# Runs the scheme's tests with a time limit, and lists what failed.

test_app() {
    local udid times=1 status=0 results="$work/tests.xcresult" log="$work/tests.log" kept summary
    local -a repeating=()
    case "${1:-}" in
        --repeat | --until-failure)
            times="${2:-}"
            [[ "$times" =~ ^[1-9][0-9]*$ ]] || fail "$1 takes how many times"
            # xcodebuild refuses to repeat a test once.
            ((times == 1)) || repeating=(-test-iterations "$times")
            ((times == 1)) || [[ "$1" == --repeat ]] || repeating+=(-run-tests-until-failure)
            shift 2
            ;;
    esac
    build build-for-testing
    udid="$(ready_device)"
    # Two UI tests can't drive one simulator, and the touch runner is one.
    stop_touch_runner "$udid"
    rm -rf "$results"
    cd "$root"
    # Tests in parallel would run in clones of the simulator, which boot beside it.
    limited $((seconds_per_test_run * times)) xcodebuild test-without-building "$project_flag" "$project" \
        -scheme "$scheme" -configuration Debug -destination "id=$udid" -derivedDataPath "$derived_data" \
        -resultBundlePath "$results" -collect-test-diagnostics never -parallel-testing-enabled NO \
        -test-timeouts-enabled YES -default-test-execution-time-allowance "$seconds_per_test" \
        -maximum-test-execution-time-allowance "$seconds_per_test" "${repeating[@]}" "$@" >"$log" 2>&1 || status=$?

    summary="$(limited 60 xcrun xcresulttool get test-results summary --compact --path "$results" 2>/dev/null)" || summary='{}'
    jq -r '"\(.passedTests // 0) passed, \(.failedTests // 0) failed, \(.skippedTests // 0) skipped",
        (.testFailures // [] | .[] | "  \(.testIdentifierString): \(.failureText)")' <<<"$summary"
    ((status != 0)) || return 0
    kept="$work/failures/$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$kept"
    mv "$log" "$kept/"
    [[ ! -d "$results" ]] || mv "$results" "$kept/"
    # Only the newest 10.
    find "$work/failures" -mindepth 1 -maxdepth 1 | sort -r | tail -n +11 | while IFS= read -r old; do rm -rf "$old"; done
    [[ "$summary" == *testFailures* ]] || grep -E 'error:' "$kept/tests.log" | sort -u | head -10 >&2 || true
    fail "the tests failed. The log, and the results with the tests' screenshots, stay in $kept"
}
