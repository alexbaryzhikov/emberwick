#!/usr/bin/env python3
import argparse
import math
import statistics
import sys
from collections import Counter, OrderedDict
from pathlib import Path

from playtest_map import write_map
from playtest_recording import EDGE, Recording, distance_to_box, flat_distance, grouped, short_time, turn_between

FOLDER = Path.home() / "Library/Application Support/Godot/app_userdata/Emberwick/playtests"
PAUSE_SECONDS = 5.0
NO_ACTIVITY = ("walker", "joined", "focus")
SAME_SPOT = 0.75
BEFORE_HURT = 1.0
CAMP_RADIUS = 2.0
CAMP_GRID = 0.5
CENTER_TURN = 270
CIRCLE_TURN = 360
TURN_BACK = 45
CIRCLE_BREAK = 1.0
SHARP_TURN = 60
STAY_STEP = 0.5
CLOSE_MISS = 1.5
AIMING = ("AIMING", "RELEASING")
DIRECTIONS = ("forward", "back", "left", "right")
THROW_KINDS = OrderedDict([
    ("lit", "lit something"),
    ("caught", "caught a Walker"),
    ("nothing", "nothing"),
    ("turned back", "turned back over a drop"),
    ("cancelled", "cancelled"),
    ("unfinished", "still in the hand or air at the end"),
])
NEVER_KNOWN = [
    "why the player did something, what they were looking at, and whether it was fun",
    "which key, button or device caused an action: only the action's name is recorded",
    "what stood between the hero and a goal on screen: only positions and the room's boxes are recorded",
]


def share(part, whole):
    return "%d%%" % round(100 * part / whole) if whole else "no time to compare with"


def spot(point):
    return "(%.1f, %.1f)" % (point[0], point[-1])


def metres(value):
    return "unknown" if value is None else "%.1f m" % value


def seconds(value):
    return "unknown" if value is None else "%.1f s" % value


def average(values, unit):
    values = [value for value in values if value is not None]
    return "%.2f %s" % (sum(values) / len(values), unit) if values else "an unknown time or distance (no such case)"


def table(rows):
    widths = [max(len(str(row[i])) for row in rows) for i in range(len(rows[0]))]
    return ["  " + "  ".join(str(cell).ljust(width) for cell, width in zip(row, widths)).rstrip() for row in rows]


def within(steps, start, end):
    parts = []
    for step in steps:
        inside = min(end, step.start + step.seconds) - max(start, step.start)
        if inside > 0:
            part = inside / step.seconds
            parts.append(step._replace(distance=step.distance * part, side=step.side * part, forward=step.forward * part))
    return parts


def walked(steps):
    metres_by_direction = Counter()
    for step in steps:
        if step.distance:
            angle = math.degrees(math.atan2(step.side, step.forward))
            direction = "forward" if abs(angle) <= 45 else "back" if abs(angle) >= 135 else "right" if angle > 0 else "left"
            metres_by_direction[direction] += step.distance
    return metres_by_direction


def walked_text(steps):
    by_direction = walked(steps)
    total = sum(by_direction.values())
    if total < 0.1:
        return "stood still"
    return "walked %.1f m (%s)" % (total, ", ".join("%s %s" % (direction, share(by_direction[direction], total)) for direction in DIRECTIONS if by_direction[direction]))


def is_aiming(sample):
    return any(state in AIMING for state in sample.doing)


def raised_seconds(attempt):
    return attempt.seconds_in(lambda step: any("RAIS" in state.upper() for state in step.before.states.values()))


def has_raised_state(recording):
    return any("RAIS" in name.upper() for names in recording.session.get("states", {}).values() for name in names)


def loose_light_seconds(attempt):
    return attempt.seconds_in(lambda step: step.before.light_radius > 0 and step.before.lantern != "LANDED")


def pauses(attempt):
    active = [(0.0, 0.0), (attempt.seconds, attempt.seconds)]
    for step in attempt.steps:
        if step.moving or step.before.doing:
            active.append((step.start + step.still if step.moving else step.start, step.start + step.seconds))
    for line in attempt.events:
        if line["e"] not in NO_ACTIVITY:
            active.append((attempt.at(line["f"]), attempt.at(line["f"])))
    active.sort()
    found = []
    reached = 0.0
    for start, end in active:
        if start - reached >= PAUSE_SECONDS:
            found.append((reached, start))
        reached = max(reached, end)
    return found


def describe_pause(attempt, start, end):
    samples = [step.before for step in attempt.steps if step.start < end and step.start + step.seconds > start]
    text = "pause of %.1f s" % (end - start)
    if not samples:
        return text
    text += " at %s" % spot(samples[0].at)
    cursors = {(sample.values.get("cursor_x"), sample.values.get("cursor_y")) for sample in samples}
    return text + (", moving the cursor" if len(cursors) > 2 else "")


def describe_hurt(attempt, line):
    end = attempt.at(line["f"])
    steps = within(attempt.steps, end - BEFORE_HURT, end)
    parts = ["hurt by %s, %d left" % (" and ".join(line["by"]) or "someone unknown", line["hearts"]), "at %s" % spot(line["at"])]
    for name in line["by"]:
        before = [event for event in attempt.all("walker") if event["who"] == name and event["f"] <= line["f"]]
        for state, words in (("WINDUP", "wound up"), ("LUNGE", "lunged")):
            starts = [event for event in before if event["to"] == state]
            if starts:
                parts.append("%s %.1f s before from %.1f m" % (words, end - attempt.at(starts[-1]["f"]), starts[-1]["hero_distance"]))
    doing = walked_text(steps)
    states = [state.lower() for step in steps for state in step.before.doing]
    if states:
        doing += " and was " + " and ".join(OrderedDict.fromkeys(states))
    parts.append("in the second before he %s" % doing)
    parts.append("lantern %s" % line.get("lantern.state", "state unknown"))
    return "; ".join(parts)


def describe_throw(throw):
    text = "throw %d: held %s, %s far" % (throw.number, seconds(throw.hold), metres(throw.distance))
    if throw.landing:
        text += " to %s" % spot(throw.landing)
    line = throw.line("throw")
    if line and line.get("aimed") and throw.landing and flat_distance(line["aimed"], throw.landing) > 0.1:
        text += " (marked %s, stopped by a wall or drawn to a resting spot)" % spot(line["aimed"])
    return text + ": " + throw.outcome


def describe_switch(line):
    return "; ".join("%s: %s" % (word, grouped(line[word])) for word in ("appeared", "vanished") if line[word])


def describe_recall(throw, line):
    text = "recall %d after %.1f s of light, from %.1f m away" % (throw.number, line["light_seconds"], flat_distance(line["at"], line["hero_at"]))
    switched = describe_switch(line)
    return text + ("; " + switched if switched else "")


def timeline(attempt):
    entries = []
    for throw in attempt.throws:
        entries.append((attempt.at(throw.start_frame), describe_throw(throw)))
        if throw.line("recall"):
            entries.append((attempt.at(throw.line("recall")["f"]), describe_recall(throw, throw.line("recall"))))
    for line in attempt.events:
        text = {
            "hurt": lambda: describe_hurt(attempt, line),
            "woke": lambda: "%s woke, %d left" % (line["who"], line["left"]),
            "joined": lambda: "%s joined" % line["who"],
            "fall": lambda: "fell from %s" % spot(line["at"]),
            "rescued": lambda: "put back at %s" % spot(line["to"]),
            "exit_open": lambda: "the exit opened",
            "light_on": lambda: "light came on without a landing at %s" % spot(line["at"]),
            "light_off": lambda: "that light went out after %.1f s" % line["light_seconds"],
        }.get(line["e"])
        if text:
            entries.append((attempt.at(line["f"]), text()))
    switched, caught = attempt.without_landing()
    entries += [(attempt.at(line["f"]), "without a landing " + describe_switch(line)) for line in switched]
    entries += [(attempt.at(line["f"]), "without a landing caught %s" % line["who"]) for line in caught]
    entries += [(start, describe_pause(attempt, start, end)) for start, end in pauses(attempt)]
    return sorted(entries, key=lambda entry: entry[0])


def repeated_throws(attempt):
    groups = []
    for throw in attempt.throws:
        if "land" not in throw.lines:
            continue
        switched = (sorted(throw.appeared), sorted(throw.vanished))
        for group in groups:
            if group["switched"] == switched and flat_distance(group["throws"][0].landing, throw.landing) <= SAME_SPOT:
                group["throws"].append(throw)
                break
        else:
            groups.append({"switched": switched, "throws": [throw]})
    return groups


def longest_without_news(attempt):
    seen = set()
    moments = [0.0]
    for line in attempt.events:
        names = set(line.get("appeared", [])) | set(line.get("vanished", []))
        if names - seen:
            seen |= names
            moments.append(attempt.at(line["f"]))
    moments.append(attempt.seconds)
    return max((after - before, before) for before, after in zip(moments, moments[1:])) if seen else None


def turning_time(series, least):
    runs = []
    run = []

    def close():
        angle = best = 0.0
        start = turn_at = 0
        direction = 0
        for i, (_, change) in enumerate(run):
            angle += change
            if direction == 0 and abs(angle) > 0:
                direction = 1 if angle > 0 else -1
            if angle * direction > best:
                best = angle * direction
                turn_at = i + 1
            elif best - angle * direction > TURN_BACK:
                keep(start, turn_at, best * direction)
                angle = sum(change for _, change in run[turn_at:i + 1])
                direction = 1 if angle > 0 else -1
                best = abs(angle)
                start, turn_at = turn_at, i + 1
        keep(start, turn_at, best * direction)
        run.clear()

    def keep(start, end, angle):
        if abs(angle) >= least:
            runs.append((sum(duration for duration, _ in run[start:end]), angle))

    for duration, change in series:
        if change is None and duration >= CIRCLE_BREAK:
            close()
        else:
            run.append((duration, change or 0.0))
    close()
    return runs


def around_center(attempt):
    center = attempt.center()
    if not center:
        return None
    series = []
    for step in attempt.steps:
        if step.still:
            series.append((step.still, None))
        if step.moving:
            angles = [math.degrees(math.atan2(sample.at[0] - center[0], sample.at[2] - center[1])) for sample in (step.before, step.after)]
            series.append((step.moving, turn_between(*angles)))
    return turning_time(merge_still(series), CENTER_TURN)


def in_circles(attempt):
    series = []
    last = None
    for step in attempt.steps:
        if step.still:
            series.append((step.still, None))
        if step.moving and step.distance:
            heading = math.degrees(math.atan2(step.after.at[0] - step.before.at[0], step.after.at[2] - step.before.at[2]))
            change = 0.0 if last is None else turn_between(last, heading)
            if abs(change) > SHARP_TURN:
                series.append((CIRCLE_BREAK, None))
                change = 0.0
            series.append((step.moving, change))
            last = heading
    return turning_time(merge_still(series), CIRCLE_TURN)


def merge_still(series):
    merged = []
    for duration, change in series:
        if change is None and merged and merged[-1][1] is None:
            merged[-1] = (merged[-1][0] + duration, None)
        else:
            merged.append((duration, change))
    return merged


def describe_turning(runs, whole):
    parts = []
    for sign, name in ((1, "counterclockwise"), (-1, "clockwise")):
        own = [run for run in runs if run[1] * sign > 0]
        parts.append("%s %s" % (name, share(sum(run[0] for run in own), whole)))
    text = ", ".join(parts) + " of the time"
    if runs:
        longest = max(runs, key=lambda run: abs(run[1]))
        text += ", longest run %.1f turns in %.1f s" % (abs(longest[1]) / 360, longest[0])
    return text


def camping(attempt):
    time_in = Counter()
    for step in attempt.steps:
        time_in[(round(step.before.at[0] / CAMP_GRID), round(step.before.at[2] / CAMP_GRID))] += step.seconds
    if not time_in:
        return None
    reach = CAMP_RADIUS / CAMP_GRID
    near = lambda center: sum(time for cell, time in time_in.items() if math.hypot(cell[0] - center[0], cell[1] - center[1]) <= reach)
    best = max(time_in, key=near)
    return near(best), (best[0] * CAMP_GRID, best[1] * CAMP_GRID), longest_stay(attempt)


def longest_stay(attempt):
    longest = (0.0, None)
    next_start = 0.0
    for i, first in enumerate(attempt.steps):
        if first.start < next_start and first.seconds < STAY_STEP:
            continue
        next_start = first.start + STAY_STEP
        stayed = 0.0
        for step in attempt.steps[i:]:
            if flat_distance(step.before.at, first.before.at) > CAMP_RADIUS:
                break
            stayed += step.seconds
        if stayed > longest[0]:
            longest = (stayed, first)
    return longest


def island_shares(attempt):
    islands = attempt.islands()
    if len(islands) < 2:
        return None
    remembered = [box for box in attempt.floors() if box.exists != "BOTH"]
    spent = Counter()
    for step in attempt.steps:
        x, z = step.before.at[0], step.before.at[2]
        distances = [min(distance_to_box(box, x, z) for box in island) for island in islands]
        if min(distances) <= EDGE and step.before.values["vy"] == 0:
            closest = islands[distances.index(min(distances))]
            spent[max(closest, key=lambda box: box.size_x * box.size_z).name] += step.seconds
        elif any(distance_to_box(box, x, z) <= EDGE for box in remembered):
            spent["bridges and other remembered floors"] += step.seconds
        else:
            spent["in the air or off the known floors"] += step.seconds
    return spent


def fight_lines(attempts):
    lines = ["", "Fight"]
    for attempt in attempts:
        active_from = {name: 0.0 for name in attempt.walkers}
        active_from.update({line["who"]: attempt.at(line["f"]) for line in attempt.all("joined")})
        joined = {line["who"] for line in attempt.all("joined")}
        dormant = attempt.samples[0].walkers if attempt.samples else {}
        woke = {line["who"]: attempt.at(line["f"]) for line in attempt.all("woke")}
        parts = []
        for name in attempt.walkers:
            catches = sum(1 for line in attempt.all("walker") if line["who"] == name and line["to"] == "CALMED" and line["from"] != "CALMED")
            if name in woke:
                parts.append("%s %.1f s (caught %d x)" % (name, woke[name] - active_from[name], catches))
            elif dormant.get(name, {}).get("dormant") and name not in joined:
                parts.append("%s never joined" % name)
            else:
                parts.append("%s not woken (caught %d x)" % (name, catches))
        lines.append("  Time to wake, attempt %s: %s" % (label(attempt), ", ".join(parts)))
    landed = [throw for attempt in attempts for throw in attempt.throws if "land" in throw.lines]
    if landed:
        caught = Counter(len(throw.caught) for throw in landed)
        lines.append("  Walkers caught per landed throw: %.2f on average; %s" % (
            sum(len(throw.caught) for throw in landed) / len(landed),
            ", ".join("%d caught: %d throws" % (number, caught[number]) for number in sorted(caught))))
    else:
        lines.append("  Walkers caught per landed throw: unknown, none landed")
    lines += lunge_lines(attempts)
    whole = sum(attempt.seconds for attempt in attempts)
    lines += ["", "Signs of one-trick play, over %.0f s" % whole]
    runs = [around_center(attempt) for attempt in attempts]
    if all(run is None for run in runs):
        lines.append("  Circling the middle of the floor: unknown, no solid floor in the recording")
    else:
        center = next(attempt.center() for attempt in attempts if attempt.center())
        lines.append("  Circling the middle of the floor %s, at least %d degrees one way: %s" % (spot(center), CENTER_TURN, describe_turning([run for found in runs if found for run in found], whole)))
    lines.append("  Running in circles anywhere, at least one full turn one way: %s" % describe_turning([run for attempt in attempts for run in in_circles(attempt)], whole))
    for attempt in attempts:
        camp = camping(attempt)
        if camp:
            time, center, (stay, first) = camp
            lines.append("  Camping, attempt %s: %s of the time within %d m of %s; longest unbroken stay %.1f s from %s" % (label(attempt), share(time, attempt.seconds), CAMP_RADIUS, spot(center), stay, short_time(first.start)))
    spent = Counter()
    for attempt in attempts:
        spent.update(island_shares(attempt) or {})
    if spent:
        lines.append("  Time per island: " + ", ".join("%s %s" % (name, share(time, sum(spent.values()))) for name, time in spent.most_common()))
    else:
        lines.append("  Time per island: the floor is in one piece")
    return lines


def lunge_lines(attempts):
    lunges = [line for attempt in attempts for line in attempt.all("walker") if line["from"] == "LUNGE"]
    if not lunges:
        return ["  Lunges: none"]
    touch = attempts[0].recording.session["touch_distance"]
    hits = [line for line in lunges if line["hit"]]
    harmless = [line for line in lunges if not line["hit"] and line["closest"] <= touch]
    misses = sorted(line["closest"] for line in lunges if not line["hit"] and line["closest"] > touch)
    lines = ["  Lunges: %d, of which %d hit (%s)%s" % (len(lunges), len(hits), share(len(hits), len(lunges)), ", %d touched him without taking a heart" % len(harmless) if harmless else "")]
    if misses:
        close = sum(1 for miss in misses if miss <= CLOSE_MISS)
        lines.append("  Misses came within %.1f m at best and %.1f m in the middle; %d of %d within %.1f m (a touch is %.2f m)" % (misses[0], statistics.median(misses), close, len(misses), CLOSE_MISS, touch))
    return lines


def label(attempt):
    return "%d.%d" % (attempt.recording.number, attempt.number)


def attempt_table(attempts):
    rows = [("attempt", "ended", "time", "still", "aiming", "walked") + DIRECTIONS + ("hearts lost", "throws", "recalls", "falls")]
    for attempt in attempts:
        by_direction = walked(attempt.steps)
        rows.append((
            label(attempt), attempt.how, short_time(attempt.seconds),
            share(attempt.seconds_in(lambda step: not step.moving and not is_aiming(step.before)), attempt.seconds),
            share(attempt.seconds_in(lambda step: is_aiming(step.before)), attempt.seconds),
            "%.0f m" % sum(by_direction.values())) + tuple("%.0f m" % by_direction[direction] for direction in DIRECTIONS) + (
            len(attempt.all("hurt")), sum(1 for throw in attempt.throws if "throw" in throw.lines), len(attempt.all("recall")), len(attempt.all("fall"))))
    return table(rows)


def throw_lines(attempts):
    throws = [throw for attempt in attempts for throw in attempt.throws]
    if not throws:
        return ["  Throws: none"]
    kinds = Counter(kind for throw in throws for kind in throw.kinds)
    lines = ["  Throws: %d; %s%s" % (
        len(throws), ", ".join("%s: %d" % (words, kinds[kind]) for kind, words in THROW_KINDS.items() if kinds[kind]),
        " (one throw can do both)" if kinds["lit"] and kinds["caught"] else "")]
    lines.append("  On average held %s, %s far, light out for %s before the recall" % (
        average([throw.hold for throw in throws], "s"), average([throw.distance for throw in throws], "m"), average([throw.light_seconds for throw in throws], "s")))
    never = sum(1 for throw in throws if "land" in throw.lines and "recall" not in throw.lines)
    if never:
        lines.append("  %d landed and weren't recalled before the attempt ended, so their light time isn't counted" % never)
    return lines


def raised_lines(attempts):
    lines = []
    if any(has_raised_state(attempt.recording) for attempt in attempts):
        raised = sum(raised_seconds(attempt) for attempt in attempts)
        lines.append("  Raised lantern: %.1f s (%s of the time)" % (raised, share(raised, sum(attempt.seconds for attempt in attempts))))
    else:
        lines.append("  Raised lantern: this version of the game has no state of that name")
    loose = sum(loose_light_seconds(attempt) for attempt in attempts)
    if loose >= 0.1:
        found = [attempt.without_landing() for attempt in attempts]
        lines.append("  Light on while the lantern wasn't lying on the ground: %.1f s; outside of any landing things switched %d times and Walkers were caught %d times" % (
            loose, sum(len(switched) for switched, _ in found), sum(len(caught) for _, caught in found)))
    return lines


def room_lines(attempts):
    room = attempts[0].room
    ends = Counter(attempt.how for attempt in attempts)
    lines = ["", "=" * 78, "%s (%s)" % (room.title, room.path), "=" * 78]
    lines.append("  %d attempts: %s" % (len(attempts), ", ".join("%s %d" % (how, number) for how, number in ends.most_common())))
    finished = [attempt.seconds for attempt in attempts if attempt.how == "finished"]
    lines.append("  Time to finish: %s" % (", ".join(short_time(time) for time in finished) if finished else "never finished"))
    lines.append("  Restarts by button: %d" % ends["restarted"])
    lines += attempt_table(attempts)
    if any(not attempt.samples for attempt in attempts):
        lines.append("  Attempts without samples have no walking or standing times.")
    lines += throw_lines(attempts) + raised_lines(attempts)
    falls = Counter(spot(line["at"]) for attempt in attempts for line in attempt.all("fall"))
    if falls:
        lines.append("  Fell from " + ", ".join("%s%s" % (place, " x%d" % times if times > 1 else "") for place, times in falls.most_common()))
    if any(attempt.is_fight for attempt in attempts):
        lines += fight_lines([attempt for attempt in attempts if attempt.is_fight])
    for attempt in attempts:
        lines += ["", "Timeline of attempt %s, %s after %s" % (label(attempt), attempt.how, short_time(attempt.seconds))]
        entries = timeline(attempt)
        lines += ["  %s  %s" % (short_time(time), text) for time, text in entries] or ["  no throws, hits, falls or pauses"]
        lines += repetition_lines(attempt)
    return lines


def repetition_lines(attempt):
    lines = []
    groups = repeated_throws(attempt)
    landed = sum(len(group["throws"]) for group in groups)
    repeated = [group for group in groups if len(group["throws"]) > 1]
    if landed > 1:
        lines.append("  Repetition: %d landed throws, %d different ones" % (landed, len(groups)))
    for group in repeated:
        appeared, vanished = group["switched"]
        lines.append("    %d x to %s, switching %s, at %s" % (
            len(group["throws"]), spot(group["throws"][0].landing), grouped(appeared + vanished) or "nothing",
            ", ".join(short_time(attempt.at(throw.start_frame)) for throw in group["throws"])))
    news = longest_without_news(attempt)
    if news and not attempt.is_fight:
        lines.append("  Longest stretch without switching anything for the first time: %.1f s from %s" % (news[0], short_time(news[1])))
    return lines


def overview_lines(recording):
    session = recording.session
    lines = ["Recording %d: %s" % (recording.number, Path(recording.path).name)]
    changes = {True: " with uncommitted changes", False: "", None: ", unknown whether changed"}[session.get("uncommitted_changes")]
    lines.append("  Played %s for %s, game version %s%s, %s, window %s x %s" % (
        session["date"].replace("T", " "), short_time(recording.seconds), session.get("commit") or "unknown", changes, session["os"], *session["window"]))
    if not recording.has_end:
        lines.append("  The recording has no proper end: the game crashed, was killed or is still running. Up to a second is missing.")
    if recording.unreadable:
        lines.append("  %d lines could not be read and are left out" % recording.unreadable)
    if recording.seconds > 5 and recording.game_seconds < 0.97 * recording.seconds:
        lines.append("  The game ran slower than real time: %s of game time in %s. Times below are game time." % (short_time(recording.game_seconds), short_time(recording.seconds)))
    lost = [line for line in recording.focus if not line["focused"]]
    if lost:
        away = sum(next((line["t"] for line in recording.focus if line["focused"] and line["t"] >= out["t"]), recording.last["t"]) - out["t"] for out in lost)
        lines.append("  The window lost focus %d times, for %.0f s in all" % (len(lost), away))
    if not recording.attempts:
        return lines + ["  No room was played."]
    rows = [("attempt", "began", "room", "try", "ended", "time")]
    for attempt in recording.attempts:
        rows.append((label(attempt), short_time(attempt.start_clock - recording.first["t"]), attempt.room.title, attempt.attempt_in_room, attempt.how, short_time(attempt.seconds)))
    return lines + table(rows)


def report(recordings, room_filter=None):
    lines = ["PLAYTEST REPORT", ""]
    for recording in recordings:
        lines += overview_lines(recording) + [""]
    rooms = OrderedDict()
    for recording in recordings:
        for attempt in recording.attempts:
            if not room_filter or room_filter.lower() in (attempt.room.title + attempt.room.path).lower():
                rooms.setdefault(attempt.room.path, []).append(attempt)
    if room_filter and not rooms:
        lines.append("No attempt in a room called '%s'." % room_filter)
    if rooms:
        lines += ["Time per room"] + table([("room", "attempts", "total time", "ended")] + [
            (attempts[0].room.title, len(attempts), short_time(sum(attempt.seconds for attempt in attempts)),
             ", ".join("%s %d" % item for item in Counter(attempt.how for attempt in attempts).most_common())) for attempts in rooms.values()])
    for attempts in rooms.values():
        lines += room_lines(attempts)
    lines += ["", "Not in the data: " + "; ".join(NEVER_KNOWN) + "."]
    return "\n".join(lines), [attempt for attempts in rooms.values() for attempt in attempts]


def newest_first(folder):
    return sorted(Path(folder).glob("*.jsonl"), key=lambda path: path.name, reverse=True)


def find_recordings(arguments):
    if arguments.recordings:
        return arguments.recordings
    found = newest_first(FOLDER)
    if not found:
        sys.exit("No recordings in %s" % FOLDER)
    return sorted(found) if arguments.all else [next(filter(has_attempt, found), found[0])]


def has_attempt(path):
    return '"e":"attempt"' in path.read_text(encoding="utf-8", errors="replace")


def main():
    parser = argparse.ArgumentParser(description="Report on Emberwick playtest recordings.")
    parser.add_argument("recordings", nargs="*", help="recordings to read, by default the newest in which a room was played")
    parser.add_argument("--all", action="store_true", help="read every recording in the Godot user folder")
    parser.add_argument("--room", help="only rooms with this in their title or path")
    parser.add_argument("--map", metavar="FOLDER", help="write one SVG per attempt to this folder")
    arguments = parser.parse_args()
    recordings = []
    for path in find_recordings(arguments):
        recording = Recording(path)
        if not recording.session:
            print("%s is no playtest recording" % path, file=sys.stderr)
            continue
        recordings.append(recording)
        recording.number = len(recordings)
    text, attempts = report(recordings, arguments.room)
    print(text)
    if arguments.map:
        print("\nMaps")
        for attempt in attempts:
            print("  %s" % write_map(attempt, arguments.map))


if __name__ == "__main__":
    main()
