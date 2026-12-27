# Real touches without a window, through a UI test in touch-runner/ that keeps running and takes commands on a port.

touch_runner_bundle_id="ios-sim.touch-runner.xctrunner"

touch_usage() {
    cat <<'USAGE'
Points are screen points, as tree prints them.

  tap <x> <y>
  double-tap <x> <y>
  long-press <x> <y> [seconds]
  tap-label <text>              taps what a system alert, or else the app, labels exactly so
  swipe <x1> <y1> <x2> <y2> [seconds] [hold]
                                drags, then holds still for hold seconds before it lets go
  pinch <scale> [seconds]       above 1 apart, below 1 together
  type <text>                   types into the focused field, \n for a new line
  turn <orientation>            portrait, landscape-left or landscape-right
  background <seconds>          goes to the home screen and opens the app again
  tree                          the accessibility tree of the app, or of the home screen when the app isn't in front
  wait-for <seconds> <text>     waits until something on the screen has the text in its label or value, or has it as
                                its identifier. After the seconds, at most 100, it fails with what the screen shows
  wait-gone <seconds> <text>    waits until nothing has it
  wait-still <seconds> [still]  waits until the screen hasn't changed for still seconds, 0.4 by default
  stop                          ends the runner

Wait with these between touches, never with sleep.
USAGE
}

touch_screen() {
    local udid="$1" port id reply
    shift
    if [[ "$1" == stop ]]; then
        stop_touch_runner "$udid"
        return
    fi
    [[ "$1" != turn ]] || mark_changed_beyond_a_reset "$udid"
    port=$((20000 + $(cksum <<<"$udid" | cut -d ' ' -f 1) % 20000))
    # The runner answers a ping with this, so one of another simulator, app or version of its code doesn't count.
    id="$udid-$bundle_id-$(touch_runner_version)"
    [[ "$(send_touch "$port" 5 ping 2>/dev/null)" == *"$id"* ]] || start_touch_runner "$udid" "$port" "$id"
    reply="$(send_touch "$port" 120 "$*")"
    [[ "$reply" == ok* ]] || fail "$reply"
    [[ "$1" == ping || "$reply" == ok ]] || tail -n +2 <<<"$reply"
}

send_touch() {
    local port="$1" deadline=$((SECONDS + $2)) line
    exec 3<>"/dev/tcp/127.0.0.1/$port" || return
    printf '%s\n' "$3" >&3
    while ((SECONDS < deadline)) && IFS= read -r -t $((deadline - SECONDS)) line <&3; do printf '%s\n' "$line"; done
    exec 3<&-
}

touch_runner_version() {
    find "$here/touch-runner" -type f | sort | xargs cat | cksum | cut -d ' ' -f 1
}

stop_touch_runner() {
    pkill -f "^[^ ]*xcodebuild .*id=$1 .*TouchServer" || true
    simctl 30 terminate "$1" "$touch_runner_bundle_id" >/dev/null 2>&1 || true
}

# Built once per version of its code and of Xcode, for every checkout on the Mac. The project is put together here,
# because repositories that use XcodeGen ignore every *.xcodeproj.
built_touch_runner() {
    local folder
    folder="$shared/touch-runner-$(touch_runner_version)-$(xcodebuild -version | cksum | cut -d ' ' -f 1)"
    if [[ ! -d "$folder" ]]; then
        echo "ios-sim: building the touch runner, once on this Mac" >&2
        rm -rf "$folder.unfinished"
        mkdir -p "$folder.unfinished/TouchRunner.xcodeproj"
        cp "$here"/touch-runner/*.swift "$folder.unfinished/"
        cp "$here/touch-runner/project.pbxproj" "$folder.unfinished/TouchRunner.xcodeproj/"
        limited 900 xcodebuild build-for-testing -quiet -project "$folder.unfinished/TouchRunner.xcodeproj" \
            -scheme TouchRunner -destination 'generic/platform=iOS Simulator' \
            -derivedDataPath "$folder.unfinished" >"$work/touch-build.log" 2>&1 ||
            fail "the touch runner didn't build, as $work/touch-build.log says"
        mv "$folder.unfinished" "$folder"
    fi
    echo "$folder"/Build/Products/*.xctestrun
}

start_touch_runner() {
    local udid="$1" port="$2" id="$3" log="$work/touch-runner.log" runner xctestrun deadline=$((SECONDS + 180))
    xctestrun="$(with_lock touch-runner 1000 built_touch_runner)"
    stop_touch_runner "$udid"
    rm -rf "$work/touch-runner.xcresult"
    # In a process group of its own, since it outlives this command.
    set -m
    TEST_RUNNER_IOS_TOUCH_PORT="$port" TEST_RUNNER_IOS_TOUCH_ID="$id" TEST_RUNNER_IOS_TOUCH_APP="$bundle_id" \
        nohup xcodebuild test-without-building -xctestrun "$xctestrun" -destination "id=$udid" \
        -resultBundlePath "$work/touch-runner.xcresult" -only-testing:TouchRunner/TouchServer/testServe \
        >"$log" 2>&1 </dev/null &
    runner=$!
    set +m
    until [[ "$(send_touch "$port" 5 ping 2>/dev/null)" == *"$id"* ]]; do
        kill -0 "$runner" 2>/dev/null || { tail -20 "$log" >&2; fail "the touch runner ended, as $log says"; }
        ((SECONDS < deadline)) || fail "the touch runner didn't answer within 180s. Its log is $log"
        sleep 0.2
    done
}
