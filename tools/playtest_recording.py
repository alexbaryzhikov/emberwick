import json
import math
import re
from collections import Counter, OrderedDict, namedtuple

SAMPLE_FRAMES = 6
STILL_SPEED = 0.15
TELEPORT = 2.5
FLOOR_TOLERANCE = 0.2
WALL_HEIGHT = 0.4
TOUCHING = 0.06
SMALLEST_ISLAND = 1.0
EDGE = 0.4
IDLE = "NONE"

Step = namedtuple("Step", "start seconds still moving before after distance side forward")
Box = namedtuple("Box", "name exists x y z size_x size_y size_z yaw")


def short_time(seconds):
    return "%d:%04.1f" % (int(seconds) // 60, seconds % 60)


def grouped(names):
    counts = OrderedDict()
    for name in names:
        stem = re.sub(r"\d+$", "", name) or name
        counts.setdefault(stem, []).append(name)
    return ", ".join(found[0] if len(found) == 1 else "%s x%d" % (stem, len(found)) for stem, found in counts.items())


def flat_distance(a, b):
    return math.hypot(a[0] - b[0], a[-1] - b[-1])


def turned(x, z, yaw):
    angle = math.radians(yaw)
    return x * math.cos(angle) - z * math.sin(angle), x * math.sin(angle) + z * math.cos(angle)


def box_corners(box):
    corners = []
    for sign_x, sign_z in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        x, z = turned(sign_x * box.size_x / 2, sign_z * box.size_z / 2, -box.yaw)
        corners.append((box.x + x, box.z + z))
    return corners


def box_bounds(box):
    corners = box_corners(box)
    return (min(c[0] for c in corners), min(c[1] for c in corners), max(c[0] for c in corners), max(c[1] for c in corners))


def distance_to_box(box, x, z):
    local_x, local_z = turned(x - box.x, z - box.z, box.yaw)
    return math.hypot(max(abs(local_x) - box.size_x / 2, 0), max(abs(local_z) - box.size_z / 2, 0))


class Room:
    def __init__(self, line, columns):
        self.path = line["room"]
        self.title = line["title"]
        self.rests = line.get("rests") or []
        self.exit = line.get("exit")
        self.boxes = [Box(*(dict(zip(columns, values))[field] for field in Box._fields)) for values in line.get("boxes", [])]


class Sample:
    def __init__(self, line, session, walker_names):
        values = dict(zip(session["sample_columns"], line["v"]))
        self.frame = line["f"]
        self.values = values
        self.at = (values["x"], values["y"], values["z"])
        self.facing = values["facing"]
        self.hearts = values["hearts"]
        self.lantern = values.get("lantern.state")
        self.states = {name: value for name, value in values.items() if "." in name}
        self.doing = [value for name, value in values.items() if name.startswith("hero.") and value != IDLE]
        self.light = (values["light_x"], values["light_y"], values["light_z"])
        self.light_radius = values["light_radius"]
        self.walkers = OrderedDict((name, dict(zip(session["walker_columns"], row))) for name, row in zip(walker_names, line["w"]))


class Throw:
    def __init__(self, number):
        self.number = number
        self.lines = {}
        self.appeared = []
        self.vanished = []
        self.caught = []
        self.woken = []

    def line(self, *events):
        for event in events:
            if event in self.lines:
                return self.lines[event]
        return None

    @property
    def start_frame(self):
        return min(line["f"] for line in self.lines.values())

    @property
    def hold(self):
        line = self.line("let_go", "windup_cancelled")
        return line["hold"] if line else None

    @property
    def landing(self):
        line = self.line("land")
        if line:
            return line["at"]
        line = self.line("throw")
        return line.get("landing") if line else None

    @property
    def distance(self):
        line = self.line("throw")
        return flat_distance(line["from"], self.landing) if line and self.landing else None

    @property
    def light_seconds(self):
        line = self.line("recall")
        return line["light_seconds"] if line else None

    @property
    def kinds(self):
        if "land" in self.lines:
            did = ["lit"] if self.appeared or self.vanished else []
            return did + ["caught"] if self.caught else did or ["nothing"]
        if "turn_back" in self.lines:
            return ["turned back"]
        if "windup_cancelled" in self.lines:
            return ["cancelled"]
        return ["unfinished"]

    @property
    def outcome(self):
        parts = []
        if self.appeared:
            parts.append("appeared: " + grouped(self.appeared))
        if self.vanished:
            parts.append("vanished: " + grouped(self.vanished))
        if self.caught:
            parts.append("caught " + ", ".join(self.caught))
        if self.woken:
            parts.append("woke " + ", ".join(self.woken))
        if parts:
            return "; ".join(parts)
        return {
            "nothing": "lit nothing and caught nobody",
            "turned back": "turned back over a drop",
            "cancelled": "cancelled before the throw",
            "unfinished": "the attempt ended before it landed",
        }[self.kinds[0]]


class Attempt:
    def __init__(self, line, recording):
        self.recording = recording
        self.number = line["a"]
        self.attempt_in_room = line["try"]
        self.room = recording.rooms[line["room"]]
        self.walkers = line["walkers"]
        self.exit_open_at_start = line.get("exit_open")
        self.start_frame = line["f"]
        self.start_clock = line["t"]
        self.ticks = recording.session["physics_ticks"]
        self.events = []
        self.samples = []
        self.how = "cut off"
        self.end_frame = line["f"]

    def add(self, line):
        self.end_frame = line["f"]
        if line["e"] == "sample":
            self.samples.append(Sample(line, self.recording.session, self.walkers))
        elif line["e"] == "attempt_end":
            self.how = line["how"]
        else:
            self.events.append(line)

    def finish(self):
        self.seconds = (self.end_frame - self.start_frame) / self.ticks
        self.is_fight = bool(self.walkers)
        self.steps = self._steps()
        self.throws = self._throws()

    def at(self, frame):
        return (frame - self.start_frame) / self.ticks

    def all(self, *events):
        return [line for line in self.events if line["e"] in events]

    def sample_at(self, frame):
        found = None
        for sample in self.samples:
            if sample.frame > frame:
                break
            found = sample
        return found or (self.samples[0] if self.samples else None)

    def _steps(self):
        steps = []
        jumps = [line["f"] for line in self.all("rescued")]
        falls = self._falls()
        for before, after in zip(self.samples, self.samples[1:]):
            seconds = (after.frame - before.frame) / self.ticks
            moving = min(SAMPLE_FRAMES / self.ticks, seconds)
            dx, dz = after.at[0] - before.at[0], after.at[2] - before.at[2]
            distance = math.hypot(dx, dz)
            is_jump = any(before.frame < frame <= after.frame for frame in jumps) or distance > TELEPORT
            is_falling = any(start < after.frame and before.frame < end for start, end in falls)
            side = forward = 0.0
            if distance < STILL_SPEED * moving or is_jump or is_falling:
                distance, still, moving = 0.0, 0.0 if is_falling else seconds, 0.0
            else:
                still = seconds - moving
                facing = math.radians(before.facing + turn_between(before.facing, after.facing) / 2)
                forward = -math.sin(facing) * dx - math.cos(facing) * dz
                side = math.cos(facing) * dx - math.sin(facing) * dz
            steps.append(Step(self.at(before.frame), seconds, still, moving, before, after, distance, side, forward))
        if self.samples and self.end_frame > self.samples[-1].frame:
            last = self.samples[-1]
            left = (self.end_frame - last.frame) / self.ticks
            is_moving = steps and steps[-1].moving > 0
            steps.append(Step(self.at(last.frame), left, 0.0 if is_moving else left, left if is_moving else 0.0, last, last, 0.0, 0.0, 0.0))
        return steps

    def _falls(self):
        falls = []
        for line in self.all("fall"):
            ends = [end["f"] for end in self.all("rescued") if end["f"] >= line["f"]]
            falls.append((line["f"], ends[0] if ends else self.end_frame))
        return falls

    def _throws(self):
        throws = OrderedDict()
        for line in self.events:
            if "throw" in line and line["throw"] > 0:
                throw = throws.setdefault(line["throw"], Throw(line["throw"]))
                throw.lines.setdefault(line["e"], line)
        for throw in throws.values():
            land = throw.line("land")
            if not land:
                continue
            recall = throw.line("recall")
            until = recall["f"] if recall else self.end_frame + 1
            for line in self.events:
                if line is land or (line["e"] == "switch" and land["f"] < line["f"] < until):
                    throw.appeared += [name for name in line["appeared"] if name not in throw.appeared]
                    throw.vanished += [name for name in line["vanished"] if name not in throw.vanished]
                if land["f"] <= line["f"] <= until:
                    if line["e"] == "walker" and line["to"] == "CALMED" and line["who"] not in throw.caught:
                        throw.caught.append(line["who"])
                    if line["e"] == "woke":
                        throw.woken.append(line["who"])
        return list(throws.values())

    def without_landing(self):
        spans = [(throw.lines["land"]["f"], throw.lines["recall"]["f"] if "recall" in throw.lines else self.end_frame) for throw in self.throws if "land" in throw.lines]
        loose = [line for line in self.events if not any(start <= line["f"] <= end for start, end in spans)]
        switched = [line for line in loose if line["e"] == "switch"]
        caught = [line for line in loose if line["e"] == "walker" and line["to"] == "CALMED"]
        return switched, caught

    def seconds_in(self, test):
        return sum(step.seconds for step in self.steps if test(step))

    def floors(self):
        levels = Counter()
        for step in self.steps:
            if step.before.values["vy"] == 0:
                levels[round(step.before.at[1], 1)] += step.seconds
        levels = [level for level, seconds in levels.items() if seconds >= 1.0] or [round(self.samples[0].at[1], 1)] if self.samples else [0.0]
        return [box for box in self.room.boxes if any(abs(box.y + box.size_y / 2 - level) <= FLOOR_TOLERANCE for level in levels)]

    def walls(self):
        floors = self.floors()
        ground = max([box.y + box.size_y / 2 for box in floors] or [0.0])
        return [box for box in self.room.boxes if box not in floors and box.y + box.size_y / 2 > ground + FLOOR_TOLERANCE]

    def islands(self):
        islands = []
        for box in [floor for floor in self.floors() if floor.exists == "BOTH"]:
            left, near, right, far = box_bounds(box)
            joined = [box]
            apart = []
            for island in islands:
                if any(l <= right + TOUCHING and r >= left - TOUCHING and n <= far + TOUCHING and f >= near - TOUCHING for l, n, r, f in map(box_bounds, island)):
                    joined += island
                else:
                    apart.append(island)
            islands = apart + [joined]
        area = lambda island: sum(box.size_x * box.size_z for box in island)
        return sorted([island for island in islands if area(island) >= SMALLEST_ISLAND], key=area, reverse=True)

    def center(self):
        boxes = [box for island in self.islands() for box in island]
        area = sum(box.size_x * box.size_z for box in boxes)
        if not area:
            return None
        return (sum(box.x * box.size_x * box.size_z for box in boxes) / area, sum(box.z * box.size_x * box.size_z for box in boxes) / area)


class Recording:
    def __init__(self, path):
        self.path = path
        self.session = {}
        self.rooms = {}
        self.attempts = []
        self.focus = []
        self.unreadable = 0
        self.has_end = False
        self.first = self.last = None
        current = None
        with open(path, encoding="utf-8", errors="replace") as file:
            for text in file:
                try:
                    line = json.loads(text)
                    event = line["e"]
                except (ValueError, KeyError, TypeError):
                    self.unreadable += 1
                    continue
                self.first = self.first or line
                self.last = line
                if event == "session":
                    self.session = line
                elif event == "room":
                    self.rooms[line["room"]] = Room(line, self.session["box_columns"])
                elif event == "attempt":
                    current = Attempt(line, self)
                    self.attempts.append(current)
                elif event == "focus":
                    self.focus.append(line)
                elif event == "session_end":
                    self.has_end = True
                if current and event != "attempt" and line.get("a") == current.number:
                    current.add(line)
        for attempt in self.attempts:
            attempt.finish()

    @property
    def seconds(self):
        return self.last["t"] - self.first["t"] if self.first else 0.0

    @property
    def game_seconds(self):
        return (self.last["f"] - self.first["f"]) / self.session["physics_ticks"] if self.first else 0.0


def turn_between(before, after):
    return (after - before + 180) % 360 - 180
