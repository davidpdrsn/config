#!/usr/bin/env python3
"""Keep events in David's General calendar for today's rain in Copenhagen.

It reads the forecast with `ax weather`, adds an event for each spell of rain,
sleet or snow, moves or removes the events when the forecast changes, and
deletes the events of earlier days. It only touches events whose notes hold
MARKER.

Exit codes: 0 on success, 75 when DMI's forecast couldn't be fetched, which
the hourly watch skips quietly, and 1 when the calendar failed.
"""

from datetime import datetime, timedelta
import json
import os
import subprocess
import sys
import time

CALENDAR = "General"
MARKER = "Added by rain-calendar-sync."
CLEANUP_DAYS = 14
WEATHER_ATTEMPTS = 5
WEATHER_RETRY_SECONDS = 30
EXIT_NO_FORECAST = 75

os.environ["TZ"] = "Europe/Copenhagen"
time.tzset()


class AxError(Exception):
    pass


def ax(*args):
    try:
        result = subprocess.run(
            ["ax", "--json", *args], capture_output=True, text=True,
            timeout=120,
        )
    except subprocess.TimeoutExpired as error:
        raise AxError(f"ax {' '.join(args)}: timed out after 120s") from error
    if result.returncode:
        raise AxError(f"ax {' '.join(args)}: {result.stderr.strip()}")
    return json.loads(result.stdout)


def local(text):
    return datetime.fromisoformat(text).astimezone()


def ax_time(moment):
    return moment.strftime("%Y-%m-%d %H:%M")


def minutes(delta):
    return f"{int(delta.total_seconds() // 60)}m"


def managed_events(first_day, days):
    events = ax(
        "calendar", "list", "--calendar", CALENDAR,
        "--from", first_day.strftime("%Y-%m-%d"), "--days", str(days),
    ) or []
    return [event for event in events if MARKER in event["notes"]]


def notes(spell):
    return f"{spell['mm']:.1f} mm forecast by DMI.\n\n{MARKER}"


def delete_earlier_days(today):
    first_day = today - timedelta(days=CLEANUP_DAYS)
    for event in managed_events(first_day, CLEANUP_DAYS):
        if local(event["start"]).date() < today:
            ax("calendar", "delete", event["id"])
            print(f"deleted {event['title']} on {event['start']}")


def forecast():
    for attempt in range(WEATHER_ATTEMPTS):
        try:
            return ax("weather")["spells"]
        except AxError as error:
            print(error, file=sys.stderr)
            if attempt + 1 < WEATHER_ATTEMPTS:
                time.sleep(WEATHER_RETRY_SECONDS)
    return None


def sync_today(today, hour_start, spells):
    # Events that ended before this hour are history the forecast no longer
    # covers, so they stay as they are.
    live = [
        event for event in managed_events(today, 1)
        if local(event["end"]) > hour_start
    ]

    for spell in spells:
        title = spell["kind"].capitalize()
        start, end = local(spell["start"]), local(spell["end"])
        same = next(
            (e for e in live if e["title"] == title
             and local(e["start"]) == start and local(e["end"]) == end),
            None,
        )
        # The forecast starts at this hour, so rain that began earlier shows
        # as a spell from this hour. Extend the ongoing event instead.
        ongoing = next(
            (e for e in live if e["title"] == title
             and local(e["start"]) < hour_start == start),
            None,
        )
        if same:
            live.remove(same)
            if same["notes"] != notes(spell):
                ax("calendar", "update", same["id"], "--notes", notes(spell))
        elif ongoing:
            live.remove(ongoing)
            ax(
                "calendar", "update", ongoing["id"],
                "--duration", minutes(end - local(ongoing["start"])),
                "--notes", notes(spell),
            )
            print(f"extended {title} from {ongoing['start']} to {end}")
        else:
            ax(
                "calendar", "add", title, "--calendar", CALENDAR,
                "--start", ax_time(start), "--duration", minutes(end - start),
                "--notes", notes(spell),
            )
            print(f"added {title} {start} to {end}")

    for event in live:
        start = local(event["start"])
        if start < hour_start:
            # The rain stopped earlier than forecast. Keep the part that
            # happened.
            ax(
                "calendar", "update", event["id"],
                "--duration", minutes(hour_start - start),
            )
            print(f"ended {event['title']} from {event['start']} at {hour_start}")
        else:
            ax("calendar", "delete", event["id"])
            print(f"deleted {event['title']} on {event['start']}")


def main():
    now = datetime.now().astimezone()
    today = now.date()
    hour_start = now.replace(minute=0, second=0, microsecond=0)
    try:
        delete_earlier_days(today)
        spells = forecast()
        if spells is None:
            return EXIT_NO_FORECAST
        sync_today(today, hour_start, spells)
    except AxError as error:
        print(error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
