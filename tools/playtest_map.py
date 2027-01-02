from pathlib import Path
from xml.sax.saxutils import escape

from playtest_recording import box_bounds, box_corners, flat_distance, short_time

LONG_SIDE = 1100
SHORT_SIDE = 420
PADDING = 2.0
PANEL = 290
HEADER = 70
SURFACE = "#ffffff"
INK = "#191919"
FAINT_INK = "#666666"
FLOOR = "#eeeeec"
WALL = "#a9aaa5"
THROW = "#f47230"
HURT = "#dc3c3d"
WALKER = "#8d8d8d"
EARLY = (0xA9, 0xCD, 0xF5)
LATE = (0x0B, 0x2F, 0x63)
PATH_PARTS = 200
SAME_LIGHT = 0.5
LETTER_WIDTH = 0.56
LABEL_PLACES = ((10, 5), (10, -9), (10, 20), (-10, 5), (-10, -9), (-10, 20), (10, 35), (10, -24), (-10, 35), (-10, -24))


def time_colour(share):
    return "#%02x%02x%02x" % tuple(round(a + (b - a) * share) for a, b in zip(EARLY, LATE))


class Map:
    def __init__(self, attempt):
        self.attempt = attempt
        self.parts = []
        self.labels = []
        self.taken = []
        points = [sample.at for sample in attempt.samples] + [throw.landing for throw in attempt.throws if throw.landing]
        points += [(walker["x"], 0, walker["z"]) for sample in attempt.samples for walker in sample.walkers.values()]
        bounds = [box_bounds(box) for box in attempt.room.boxes] + [(point[0], point[2], point[0], point[2]) for point in points]
        self.left = min(bound[0] for bound in bounds) - PADDING
        self.top = min(bound[1] for bound in bounds) - PADDING
        across = max(bound[2] for bound in bounds) + PADDING - self.left
        down = max(bound[3] for bound in bounds) + PADDING - self.top
        self.scale = max(LONG_SIDE / max(across, down), SHORT_SIDE / min(across, down))
        self.width = across * self.scale
        self.height = max(down * self.scale, 560)

    def at(self, x, z):
        return (x - self.left) * self.scale, (z - self.top) * self.scale + HEADER

    def add(self, kind, **attributes):
        text = attributes.pop("text", None)
        written = " ".join('%s="%s"' % (name.rstrip("_").replace("_", "-"), "%.1f" % value if isinstance(value, float) else value) for name, value in attributes.items())
        self.parts.append("<%s %s/>" % (kind, written) if text is None else "<%s %s>%s</%s>" % (kind, written, escape(text), kind))

    def label(self, x, y, text, size=15, colour=INK, anchor="start", weight="normal"):
        self.add("text", x=float(x), y=float(y), font_size=size, fill=colour, text_anchor=anchor, font_weight=weight, paint_order="stroke", stroke=SURFACE, stroke_width=3, text=text)

    def label_near(self, x, y, text, size=14, colour=INK, weight="bold"):
        width = len(text) * size * LETTER_WIDTH
        for across, down in LABEL_PLACES:
            left = x + across if across > 0 else x + across - width
            area = (left, y + down - size, left + width, y + down + 3)
            if not any(area[0] < other[2] and area[2] > other[0] and area[1] < other[3] and area[3] > other[1] for other in self.taken):
                break
        else:
            return
        self.taken.append(area)
        self.labels.append((x + across, y + down, text, size, colour, "start" if across > 0 else "end", weight))

    def line(self, points, **style):
        self.add("polyline", points=" ".join("%.1f,%.1f" % self.at(x, z) for x, z in points), fill="none", stroke_linecap="round", stroke_linejoin="round", **style)

    def cross(self, x, y, size, **style):
        self.add("path", d="M%.1f %.1fL%.1f %.1fM%.1f %.1fL%.1f %.1f" % (x - size, y - size, x + size, y + size, x - size, y + size, x + size, y - size), fill="none", stroke_linecap="round", **style)

    def box(self, box, **style):
        self.add("polygon", points=" ".join("%.1f,%.1f" % self.at(*corner) for corner in box_corners(box)), **style)

    def draw(self):
        self.draw_room()
        self.draw_light()
        self.draw_walkers()
        self.draw_path()
        self.draw_trouble()
        self.draw_throws()
        for label in self.labels:
            self.label(*label)
        self.draw_titles()
        self.draw_legend()
        width = height = max(self.width + PANEL, self.height + HEADER + 10)
        return "\n".join(['<svg xmlns="http://www.w3.org/2000/svg" width="%.0f" height="%.0f" viewBox="0 0 %.0f %.0f" font-family="Helvetica, Arial, sans-serif">' % (width, height, width, height),
                          '<rect width="100%%" height="100%%" fill="%s"/>' % SURFACE] + self.parts + ["</svg>", ""])

    def draw_room(self):
        floors = self.attempt.floors() if self.attempt.samples else []
        walls = self.attempt.walls() if self.attempt.samples else self.attempt.room.boxes
        for boxes, colour in ((floors, FLOOR), (walls, WALL)):
            for box in boxes:
                if box.exists == "BOTH":
                    self.box(box, fill=colour)
        for box in floors + walls:
            if box.exists != "BOTH":
                self.box(box, fill=FLOOR if box in floors else WALL, fill_opacity=0.35, stroke=FAINT_INK, stroke_width=1.2, stroke_dasharray="6 4" if box.exists == "PAST_ONLY" else "2 3")
        for rest in self.attempt.room.rests:
            x, y = self.at(rest[0], rest[2])
            self.add("rect", x=x - 5, y=y - 5, width=10, height=10, fill="none", stroke=FAINT_INK, stroke_width=1.5)
        if self.attempt.room.exit:
            x, y = self.at(self.attempt.room.exit[0], self.attempt.room.exit[2])
            self.label(x, y + 5, "exit", anchor="middle", colour=FAINT_INK)

    def draw_light(self):
        radius = self.attempt.recording.session["light_radius"] * self.scale
        drawn = []
        for throw in self.attempt.throws:
            if "land" in throw.lines and not any(flat_distance(throw.landing, other) < SAME_LIGHT for other in drawn):
                drawn.append(throw.landing)
                x, y = self.at(throw.landing[0], throw.landing[2])
                self.add("circle", cx=x, cy=y, r=radius, fill=THROW, fill_opacity=0.05, stroke=THROW, stroke_opacity=0.45, stroke_width=1)

    def draw_walkers(self):
        for name in self.attempt.walkers:
            points = []
            for sample in self.attempt.samples:
                walker = sample.walkers.get(name)
                if walker and (not points or points[-1] != (walker["x"], walker["z"])):
                    points.append((walker["x"], walker["z"]))
            if not points:
                continue
            self.line(points, stroke=WALKER, stroke_width=1.3, stroke_opacity=0.55)
            x, y = self.at(*points[0])
            self.add("circle", cx=x, cy=y, r=5, fill=WALKER)
            self.label_near(x, y, name, size=13, colour=FAINT_INK, weight="normal")

    def draw_path(self):
        steps = [step for step in self.attempt.steps if step.distance]
        whole = self.attempt.seconds or 1.0
        pieces = []
        for step in steps:
            part = int(PATH_PARTS * step.start / whole)
            start, end = (step.before.at[0], step.before.at[2]), (step.after.at[0], step.after.at[2])
            if pieces and pieces[-1][0] == part and pieces[-1][1][-1] == start:
                pieces[-1][1].append(end)
            else:
                pieces.append((part, [start, end]))
        for part, points in pieces:
            self.line(points, stroke=time_colour(part / PATH_PARTS), stroke_width=3)
        if self.attempt.samples:
            first, last = self.attempt.samples[0].at, self.attempt.samples[-1].at
            for point, text in ((first, "start"), (last, self.attempt.how)):
                x, y = self.at(point[0], point[2])
                self.add("circle", cx=x, cy=y, r=6, fill=time_colour(0.0 if text == "start" else 1.0), stroke=SURFACE, stroke_width=2)
                self.label_near(x, y, text, size=15)

    def draw_throws(self):
        numbers = {}
        for throw in self.attempt.throws:
            line = throw.line("throw")
            if not line or not throw.landing:
                continue
            start, end = self.at(line["from"][0], line["from"][2]), self.at(throw.landing[0], throw.landing[2])
            self.add("line", x1=start[0], y1=start[1], x2=end[0], y2=end[1], stroke=THROW, stroke_width=1.3, stroke_dasharray="5 4", stroke_opacity=0.8)
            has_landed = "land" in throw.lines
            self.add("circle", cx=end[0], cy=end[1], r=5, fill=THROW if has_landed else SURFACE, stroke=SURFACE if has_landed else THROW, stroke_width=2)
            place = (round(end[0] / 18), round(end[1] / 18))
            numbers.setdefault(place, (end, []))[1].append(throw.number)
        for end, found in numbers.values():
            text = ", ".join(map(str, found[:4])) + (" +%d" % (len(found) - 4) if len(found) > 4 else "")
            self.label_near(end[0], end[1], text)

    def draw_trouble(self):
        for line in self.attempt.all("hurt"):
            x, y = self.at(line["at"][0], line["at"][2])
            self.cross(x, y, 8, stroke=SURFACE, stroke_width=7)
            self.cross(x, y, 8, stroke=HURT, stroke_width=3.5)
            self.label_near(x, y, "hurt " + short_time(self.attempt.at(line["f"])))
        for line in self.attempt.all("fall"):
            x, y = self.at(line["at"][0], line["at"][2])
            self.add("path", d="M%.1f %.1fl9 -15l-18 0z" % (x, y + 7), fill=INK, stroke=SURFACE, stroke_width=2)
            self.label_near(x, y, "fell " + short_time(self.attempt.at(line["f"])))

    def draw_titles(self):
        attempt = self.attempt
        self.label(16, 30, "%s, try %d: %s after %s" % (attempt.room.title, attempt.attempt_in_room, attempt.how, short_time(attempt.seconds)), size=22, weight="bold")
        self.label(16, 53, "%s, seen from above" % attempt.recording.session["date"].replace("T", " "), colour=FAINT_INK)

    def draw_legend(self):
        x = self.width + 20
        y = HEADER + 20
        for i in range(40):
            self.add("rect", x=x + i * 5, y=y, width=5.5, height=12, fill=time_colour(i / 39))
        self.label(x, y + 32, "0:00", size=14, colour=FAINT_INK)
        self.label(x + 200, y + 32, short_time(self.attempt.seconds), size=14, colour=FAINT_INK, anchor="end")
        self.label(x, y - 8, "The hero's path by time", size=14)
        y += 68
        rows = [
            (lambda: (self.add("line", x1=x, y1=y, x2=x + 20, y2=y, stroke=THROW, stroke_width=1.3, stroke_dasharray="5 4"), self.add("circle", cx=x + 24, cy=y, r=5, fill=THROW)), "throw, by number"),
            (lambda: self.add("circle", cx=x + 24, cy=y, r=4, fill=SURFACE, stroke=THROW, stroke_width=2), "turned back over a drop"),
            (lambda: self.add("circle", cx=x + 16, cy=y, r=10, fill=THROW, fill_opacity=0.08, stroke=THROW, stroke_opacity=0.5), "light, %g m" % self.attempt.recording.session["light_radius"]),
            (lambda: self.cross(x + 16, y, 7, stroke=HURT, stroke_width=3.5), "lost a heart"),
            (lambda: self.add("path", d="M%.1f %.1fl9 -15l-18 0z" % (x + 16, y + 7), fill=INK), "fell"),
            (lambda: self.add("line", x1=x, y1=y, x2=x + 32, y2=y, stroke=WALKER, stroke_width=1.5), "Walker's path, dot at its start"),
            (lambda: self.add("rect", x=x + 4, y=y - 7, width=24, height=14, fill=FLOOR), "floor"),
            (lambda: self.add("rect", x=x + 4, y=y - 7, width=24, height=14, fill=WALL), "wall or obstacle"),
            (lambda: self.add("rect", x=x + 4, y=y - 7, width=24, height=14, fill="none", stroke=FAINT_INK, stroke_dasharray="6 4"), "only there in the light"),
            (lambda: self.add("rect", x=x + 4, y=y - 7, width=24, height=14, fill="none", stroke=FAINT_INK, stroke_dasharray="2 3"), "only there without light"),
            (lambda: self.add("rect", x=x + 11, y=y - 5, width=10, height=10, fill="none", stroke=FAINT_INK, stroke_width=1.5), "resting spot"),
        ]
        for draw, text in rows:
            draw()
            self.label(x + 42, y + 5, text, size=14)
            y += 30
        self.add("line", x1=x, y1=y, x2=x + 5 * self.scale, y2=y, stroke=INK, stroke_width=2)
        self.label(x, y + 20, "5 m", size=14)


def write_map(attempt, folder):
    Path(folder).mkdir(parents=True, exist_ok=True)
    stem = Path(attempt.recording.path).stem
    room = attempt.room.title.lower().replace(" ", "-")
    path = Path(folder) / ("%s_%02d_%s.svg" % (stem, attempt.number, room))
    path.write_text(Map(attempt).draw(), encoding="utf-8")
    return path
