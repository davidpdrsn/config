# This checkout's simulators: made from a shared template, booted one at a time, reset for the next agent, deleted.

device_prefix="ios-app:"
small_device_prefix="ios-app-small:"
template_prefix="ios-app-template:"

# Services an app under test doesn't need, on iOS 27. PosterBoard, the lock screen, crashes and shows a dialog on the
# Mac. The others quit at once and start again every 10 seconds, for as long as the simulator is booted.
# nanoregistrylaunchd switches pairedsyncd on again during the boot.
switched_off_services=(
    com.apple.PosterBoard
    com.apple.facetimemessagestored
    com.apple.managedappdistributiond
    com.apple.mlhostd
    com.apple.nanoregistrylaunchd
    com.apple.pairedsyncd
    com.apple.proactiveeventtrackerd
)

device_name() {
    if [[ "${1:-$kind}" == small ]]; then echo "$small_device_prefix$root"; else echo "$device_prefix$root"; fi
}

# The udids of the devices a jq condition holds for. The arguments after it are its $a, $b and $c.
find_devices() {
    simctl 30 list devices --json |
        jq -r --arg a "${2:-}" --arg b "${3:-}" --arg c "${4:-}" ".devices[][] | select($1) | .udid"
}

delete_devices() {
    local udids udid
    udids="$(find_devices "$@")"
    for udid in $udids; do
        stop_what_runs_on "$udid"
        simctl 60 shutdown "$udid" 2>/dev/null || true
        simctl 60 delete "$udid"
        rm -rf "$(launchd_folder "$udid")"
        echo "deleted the simulator $udid" >&2
    done
}

# The checkout's device, booted, and reset if another agent used it last.
ready_device() {
    local name udid user
    name="$(device_name)"
    # Empty in the middle of a rebase, which isn't another agent.
    user="${IOS_SIM_USER:-$(git -C "$root" branch --show-current)}"
    udid="$(find_devices '.name == $a and .isAvailable' "$name")"
    if [[ -z "$udid" ]] ||
        { was_used_by_another_than "$user" "$udid" && [[ -f "$(notes_on "$udid")/ios-sim-changed-beyond-a-reset" ]]; }; then
        udid="$(new_device "$name")"
    fi
    if ! boot "$udid" 120; then
        echo "ios-sim: $name didn't boot, so it is made again" >&2
        udid="$(new_device "$name")"
        boot "$udid" 120 || fail "the new simulator $name didn't boot either"
    fi
    if was_used_by_another_than "$user" "$udid"; then
        echo "ios-sim: resetting $name for $user" >&2
        reset_device "$udid"
    fi
    [[ -z "$user" ]] || echo "$user" >"$(notes_on "$udid")/ios-sim-user"
    echo "$udid"
}

was_used_by_another_than() {
    local last_user
    last_user="$(cat "$(notes_on "$2")/ios-sim-user" 2>/dev/null || true)"
    [[ -n "$1" && -n "$last_user" && "$1" != "$last_user" ]]
}

# The device's own folder, so that what is noted about it goes when the device does.
notes_on() {
    echo "$HOME/Library/Developer/CoreSimulator/Devices/$1"
}

mark_changed_beyond_a_reset() {
    : >"$(notes_on "$1")/ios-sim-changed-beyond-a-reset"
}

reset_device() {
    local udid="$1" apps app
    stop_what_runs_on "$udid"
    apps="$(simctl 30 listapps "$udid" | plutil -convert json -o - - |
        jq -r '.[] | select(.ApplicationType == "User") | .CFBundleIdentifier')"
    for app in $apps; do simctl 60 uninstall "$udid" "$app"; done
    simctl 30 privacy "$udid" reset all
    simctl 30 keychain "$udid" reset
    simctl 30 ui "$udid" appearance light
    simctl 30 ui "$udid" content_size large
    simctl 30 status_bar "$udid" clear
    simctl 30 pbcopy "$udid" </dev/null
    # A system alert outlives the app that caused it, but not SpringBoard.
    simctl 60 spawn "$udid" launchctl kickstart -k system/com.apple.SpringBoard >/dev/null
}

stop_what_runs_on() {
    pkill -f "^[^ ]*xcodebuild .*id=$1" || true
    simctl 30 terminate "$1" "$touch_runner_bundle_id" >/dev/null 2>&1 || true
    simctl 30 terminate "$1" "$bundle_id" >/dev/null 2>&1 || true
}

down() {
    local udid checkout names
    for udid in $(find_devices '.state != "Shutdown" and (.name == $a or .name == $b)' "$(device_name default)" "$(device_name small)"); do
        stop_what_runs_on "$udid"
    done
    for udid in $(find_devices '.state != "Shutdown" and .name == $a' "$(device_name small)"); do
        simctl 60 shutdown "$udid"
    done
    names="$(simctl 30 list devices --json | jq -r --arg a "$device_prefix" --arg b "$small_device_prefix" \
        '.devices[][].name | select(startswith($a) or startswith($b))')"
    while IFS= read -r checkout; do
        [[ -z "$checkout" || -d "${checkout#*:}" ]] || delete_devices '.name == $a' "$checkout"
    done <<<"$names"
}

# Making and booting. A first boot keeps the Mac busy for minutes, so it happens once, in a template that new devices
# are cloned from. The boot of a clone is short, but still a burst of load, so only one simulator boots at a time.

new_device() {
    local name="$1" type="$device_type"
    [[ "$kind" == default ]] || type="$small_device_type"
    delete_devices '.name == $a' "$name"
    with_lock template 1800 clone_template "$type" "$name"
}

clone_template() {
    local type="$1" name="$2" runtime build recipe template udid
    IFS=$'\t' read -r runtime build < <(simctl 30 list runtimes --json | jq -r --arg type "$type" '[.runtimes[]
        | select(.platform == "iOS" and .isAvailable and any(.supportedDeviceTypes[]; .name == $type))]
        | sort_by(.version | split(".") | map(tonumber)) | last // empty | "\(.identifier)\t\(.buildversion)"') ||
        fail "no installed iOS runtime has an $type. Set another device type in ios-sim.conf"
    # Another list of services gets a template of its own, since projects may have other versions of this script.
    recipe="$(cksum <<<"${switched_off_services[*]}" | cut -d ' ' -f 1)"
    template="$template_prefix$type $build $recipe"
    udid="$(find_devices '.name == $a and .isAvailable' "$template")"
    if [[ -z "$udid" ]]; then
        # What an interrupted run left, and the template of an older iOS.
        delete_devices '(.name | startswith($a)) and ((.isAvailable | not) or .name == $a + "unfinished" or
            ((.name | startswith($a + $b + " ")) and (.name | endswith(" " + $c))))' "$template_prefix" "$type" "$recipe"
        echo "ios-sim: making a template for the $type, once on this Mac, which takes a few minutes" >&2
        udid="$(simctl 60 create "${template_prefix}unfinished" "$type" "$runtime")"
        boot "$udid" 300 || fail "the template didn't boot"
        simctl 60 shutdown "$udid"
        simctl 30 rename "$udid" "$template"
    fi
    simctl 120 clone "$udid" "$name"
}

boot() {
    [[ -z "$(find_devices '.udid == $a and .state == "Booted"' "$1")" ]] || return 0
    with_lock boot 1800 boot_now "$@"
}

boot_now() {
    local udid="$1" seconds_to_settle="$2"
    switch_off_services "$udid" &&
        simctl 300 bootstatus "$udid" -b >/dev/null &&
        wait_until_settled "$udid" "$seconds_to_settle" &&
        check_services "$udid"
}

# launchd_sim reads the services it leaves off from here when it starts. A clone doesn't inherit them.
launchd_folder() {
    echo "/private/var/tmp/com.apple.CoreSimulator.SimDevice.$1"
}

switch_off_services() {
    local folder service
    folder="$(launchd_folder "$1")"
    mkdir -p -m 700 "$folder" && plutil -create xml1 "$folder/disabled.plist" || return
    for service in "${switched_off_services[@]}"; do
        plutil -replace "${service//./\\.}" -bool YES "$folder/disabled.plist" || return
    done
}

check_services() {
    local disabled service
    disabled="$(simctl 30 spawn "$1" launchctl print-disabled "user/$UID")" || return
    for service in "${switched_off_services[@]}"; do
        [[ "$disabled" == *"\"$service\" => disabled"* ]] ||
            echo "ios-sim: $service is on in the simulator, so a new iOS may have changed how it is switched off" >&2
    done
}

# Waits until the device's processes used under 2 CPU seconds in each of three spans of 10 seconds.
wait_until_settled() {
    local udid="$1" deadline=$((SECONDS + $2)) launchd before after quiet=0
    launchd="$(pgrep -f "^launchd_sim .*/$udid/")" || return
    after="$(tenths_of_cpu_seconds_below "$launchd")"
    while ((quiet < 3 && SECONDS < deadline)); do
        sleep 10
        before="$after"
        after="$(tenths_of_cpu_seconds_below "$launchd")"
        if ((after - before < 20)); then quiet=$((quiet + 1)); else quiet=0; fi
    done
}

tenths_of_cpu_seconds_below() {
    ps -Ao ppid=,time= | awk -v parent="$1" '$1 == parent {
        n = split($2, part, ":"); seconds = 0
        for (i = 1; i <= n; i++) seconds = seconds * 60 + part[i]
        total += seconds
    } END { printf "%d\n", total * 10 }'
}
