import json
import math
import tempfile
import unittest
import xml.dom.minidom
from pathlib import Path

import playtest_report
from playtest_map import write_map
from playtest_recording import Recording

SAMPLE_COLUMNS = ["x", "y", "z", "facing", "vx", "vy", "vz", "hearts", "hero.action", "lantern.state",
                  "lantern_x", "lantern_y", "lantern_z", "light_x", "light_y", "light_z", "light_radius",
                  "cursor_x", "cursor_y", "cursor_ground_x", "cursor_ground_z"]
FLOOR = ["Floor", "BOTH", 0, -1, 0, 20, 2, 20, 0]


class Play:
    def __init__(self, boxes=(FLOOR,), walkers=(), states=None):
        self.frame = 0
        self.place = (0.0, 0.0)
        self.facing = 0.0
        self.hearts = 3
        self.action = "NONE"
        self.lantern = "CARRIED"
        self.radius = 0.0
        self.walkers = list(walkers)
        self.lines = []
        self.add("session", format=1, date="2027-01-02T10:00:00", commit="abc1234", uncommitted_changes=False, os="macOS", window=[1920, 1080], physics_ticks=60,
                 sample_columns=SAMPLE_COLUMNS, walker_columns=["x", "y", "z", "facing", "state", "dormant"],
                 box_columns=["name", "exists", "x", "y", "z", "size_x", "size_y", "size_z", "yaw"],
                 states=states or {}, light_radius=4.0, touch_distance=0.85)
        self.add("room", room="res://rooms/test.tscn", title="Test room", boxes=list(boxes), rests=[[0, 0, 3]], exit=[0, 0, 9])
        self.add("attempt", a=1, room="res://rooms/test.tscn", title="Test room", walkers=self.walkers, exit_open=True, **{"try": 1})
        self.sample()

    def add(self, event, **details):
        line = {"t": self.frame / 60, "f": self.frame, "e": event}
        if event not in ("session", "room"):
            line["a"] = 1
        line.update(details)
        self.lines.append(line)

    def sample(self):
        x, z = self.place
        self.add("sample", v=[x, 0, z, self.facing, 0, 0, 0, self.hearts, self.action, self.lantern, x, 0.5, z, 0, 0, 0, self.radius, 0, 0, 0, 0],
                 w=[[5, 0, 5, 0, "CHASE", 0] for _ in self.walkers])

    def wait(self, seconds):
        self.frame += round(seconds * 60)

    def stand(self, seconds):
        self.wait(seconds)
        self.sample()

    def go(self, x, z, speed=5.0):
        start = self.place
        steps = max(round(math.dist(start, (x, z)) / speed * 10), 1)
        for i in range(1, steps + 1):
            self.frame += 6
            self.place = (start[0] + (x - start[0]) * i / steps, start[1] + (z - start[1]) * i / steps)
            self.sample()

    def throw_to(self, number, x, z, hold=0.5, appeared=(), light=2.0):
        here = [self.place[0], 0, self.place[1]]
        self.add("windup", throw=number, at=here, facing=0)
        self.wait(hold)
        self.add("let_go", throw=number, hold=hold)
        self.add("throw", throw=number, aimed=[x, 0, z], landing=[x, 0, z], ground=True, **{"from": here})
        self.wait(0.5)
        self.add("land", throw=number, at=[x, 0, z], appeared=list(appeared), vanished=[], in_light={})
        self.wait(light)
        self.add("recall", throw=number, at=[x, 0, z], hero_at=here, appeared=[], vanished=list(appeared), light_seconds=light)

    def end(self, how="finished"):
        self.add("attempt_end", how=how, seconds=self.frame / 60, hearts=self.hearts)
        self.add("session_end")

    def read(self, tail=""):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "2027-01-02_10-00-00.jsonl"
            path.write_text("".join(json.dumps(line) + "\n" for line in self.lines) + tail)
            recording = Recording(path)
        recording.number = 1
        return recording

    def report(self, tail=""):
        return playtest_report.report([self.read(tail)])[0]


class WalkingTest(unittest.TestCase):
    def test_directions_follow_the_facing(self):
        play = Play()
        play.go(0, -5)
        play.go(0, -3)
        play.go(3, -3)
        play.go(2, -3)
        play.end()
        walked = playtest_report.walked(play.read().attempts[0].steps)
        self.assertEqual({name: round(metres, 2) for name, metres in walked.items()}, {"forward": 5, "back": 2, "right": 3, "left": 1})

    def test_directions_turn_with_the_hero(self):
        play = Play()
        play.facing = 90
        play.sample()
        play.go(-4, 0)
        play.go(-4, -2)
        play.end()
        walked = playtest_report.walked(play.read().attempts[0].steps)
        self.assertEqual({name: round(metres, 2) for name, metres in walked.items()}, {"forward": 4, "right": 2})

    def test_left_out_samples_count_as_standing(self):
        play = Play()
        play.go(0, -5)
        play.wait(3)
        play.add("focus", focused=False)
        play.wait(4)
        play.go(0, -10)
        play.end()
        attempt = play.read().attempts[0]
        self.assertAlmostEqual(attempt.seconds_in(lambda step: not step.moving), 0, places=2)
        self.assertAlmostEqual(sum(step.still for step in attempt.steps), 7, places=2)
        self.assertAlmostEqual(attempt.seconds, 9, places=2)
        self.assertEqual([tuple(round(time, 1) for time in pause) for pause in playtest_report.pauses(attempt)], [(1.0, 8.0)])

    def test_a_pause_lasts_until_the_windup(self):
        play = Play()
        play.stand(5)
        play.wait(0.8)
        play.add("windup", throw=1, at=[0, 0, 0], facing=0)
        play.action = "AIMING"
        play.stand(0.1)
        play.end("quit")
        self.assertEqual(playtest_report.pauses(play.read().attempts[0]), [(0.0, 5.8)])

    def test_a_rescue_is_no_walk(self):
        play = Play()
        play.go(0, -5)
        play.add("fall", at=[0, 0, -5])
        play.wait(0.5)
        play.place = (0.0, -4.0)
        play.add("rescued", to=[0, 0, -4])
        play.sample()
        play.end()
        self.assertAlmostEqual(sum(playtest_report.walked(play.read().attempts[0].steps).values()), 5, places=2)


class PuzzleTest(unittest.TestCase):
    def test_repeated_throws_are_counted(self):
        play = Play()
        for number, x in ((1, 0), (2, 0.3), (3, 6)):
            play.throw_to(number, x, 5, appeared=["Bridge1", "Bridge2"])
        play.end()
        text = play.report()
        self.assertIn("Throws: 3; lit something: 3", text)
        self.assertIn("3 landed throws, 2 different ones", text)
        self.assertIn("2 x to (0.0, 5.0), switching Bridge x2, at 0:00.0, 0:03.0", text)
        self.assertIn("recall 1 after 2.0 s of light, from 5.0 m away; vanished: Bridge x2", text)
        self.assertIn("held 0.50 s", text)

    def test_things_that_switch_later_belong_to_the_throw(self):
        play = Play()
        play.throw_to(1, 0, 5)
        recall = play.lines.pop()
        play.frame -= 60
        play.add("switch", appeared=["Gate"], vanished=[])
        play.frame += 60
        play.lines.append(recall)
        play.end()
        self.assertEqual(play.read().attempts[0].throws[0].appeared, ["Gate"])

    def test_a_drop_and_an_unfinished_throw(self):
        play = Play()
        play.add("windup", throw=1, at=[0, 0, 0], facing=0)
        play.add("let_go", throw=1, hold=0.2)
        play.add("throw", throw=1, aimed=[0, 0, 5], landing=[0, 0, 5], ground=False, **{"from": [0, 0, 0]})
        play.add("turn_back", throw=1, at=[0, 0.8, 5])
        play.add("windup", throw=2, at=[0, 0, 0], facing=0)
        play.end("quit")
        text = play.report()
        self.assertIn("turned back over a drop: 1, still in the hand or air at the end: 1", text)
        self.assertIn("throw 2: held unknown, unknown far: the attempt ended before it landed", text)


class FightTest(unittest.TestCase):
    def lunge(self, play, closest, hit):
        for before, after, distance in (("CHASE", "WINDUP", 5.0), ("WINDUP", "LUNGE", 4.0)):
            play.add("walker", who="Walker1", at=[1, 0, 0], hero_distance=distance, **{"from": before, "to": after})
            play.wait(0.5)
        play.add("walker", who="Walker1", at=[1, 0, 0], hero_distance=closest, closest=closest, hit=hit, **{"from": "LUNGE", "to": "RECOVER"})

    def test_lunges_and_hurts(self):
        play = Play(walkers=["Walker1"])
        self.lunge(play, 1.2, False)
        self.lunge(play, 3.0, False)
        self.lunge(play, 0.8, False)
        self.lunge(play, 0.8, True)
        play.add("hurt", hearts=2, by=["Walker1"], at=[0, 0, 0], facing=0, **{"lantern.state": "CARRIED"})
        play.add("hurt", hearts=1, by=[], at=[0, 0, 0], facing=0)
        play.end("quit")
        text = play.report()
        self.assertIn("Lunges: 4, of which 1 hit (25%), 1 touched him without taking a heart", text)
        self.assertIn("within 1.2 m at best and 2.1 m in the middle; 1 of 2 within 1.5 m", text)
        self.assertIn("hurt by Walker1, 2 left; at (0.0, 0.0); wound up 1.0 s before from 5.0 m; lunged 0.5 s before from 4.0 m; in the second before he stood still; lantern CARRIED", text)
        self.assertIn("hurt by someone unknown, 1 left", text)

    def test_catching_and_waking(self):
        play = Play(walkers=["Walker1", "Walker2"])
        play.throw_to(1, 5, 5, light=4.0)
        recall = play.lines.pop()
        end = play.frame
        play.frame = end - 200
        play.add("walker", who="Walker1", at=[5, 0, 5], hero_distance=7, **{"from": "CHASE", "to": "CALMED"})
        play.frame = end - 20
        play.add("woke", who="Walker1", left=1)
        play.frame = end
        play.lines.append(recall)
        play.end("quit")
        text = play.report()
        self.assertIn("caught a Walker: 1", text)
        self.assertIn("Walker1 4.7 s (caught 1 x), Walker2 not woken (caught 0 x)", text)
        self.assertIn("1.00 on average; 1 caught: 1 throws", text)

    def circle(self, play, center, radius, turns, direction):
        steps = round(turns * 2 * math.pi * radius / 0.5)
        for i in range(steps + 1):
            angle = direction * turns * 2 * math.pi * i / steps
            play.place = (center[0] + radius * math.sin(angle), center[1] + radius * math.cos(angle))
            play.frame += 6
            play.sample()

    def test_circling_the_middle(self):
        play = Play(walkers=["Walker1"])
        play.place = (0.0, 6.0)
        play.sample()
        self.circle(play, (0, 0), 6, 2, 1)
        play.end("quit")
        attempt = play.read().attempts[0]
        seconds, angle = playtest_report.around_center(attempt)[0]
        self.assertAlmostEqual(angle, 720, delta=5)
        self.assertGreater(seconds / attempt.seconds, 0.95)
        self.assertEqual(len(playtest_report.in_circles(attempt)), 1)

    def test_small_circles_off_the_middle(self):
        play = Play(walkers=["Walker1"])
        play.place = (7.0, 8.5)
        play.sample()
        self.circle(play, (7, 7), 1.5, 3, -1)
        play.end("quit")
        attempt = play.read().attempts[0]
        self.assertEqual(playtest_report.around_center(attempt), [])
        self.assertAlmostEqual(playtest_report.in_circles(attempt)[0][1], -1080, delta=40)

    def test_running_to_and_fro_is_no_circling(self):
        play = Play(walkers=["Walker1"])
        for x in (9, -9, 9, -9):
            play.go(x, 1)
        play.end("quit")
        attempt = play.read().attempts[0]
        self.assertEqual((playtest_report.around_center(attempt), playtest_report.in_circles(attempt)), ([], []))

    def test_camping_and_islands(self):
        boxes = [["West", "BOTH", -5, -1, 0, 4, 2, 4, 0], ["East", "BOTH", 5, -1, 0, 4, 2, 4, 0], ["Bridge1", "PAST_ONLY", 0, -0.1, 0, 6, 0.2, 2, 0]]
        play = Play(boxes, ["Walker1"])
        play.place = (-5.0, 0.0)
        play.frame += 1
        play.sample()
        play.stand(10)
        play.go(5, 0)
        play.stand(3)
        play.end("quit")
        attempt = play.read().attempts[0]
        shares = playtest_report.island_shares(attempt)
        self.assertAlmostEqual(shares["West"], 10.3, delta=0.2)
        self.assertAlmostEqual(shares["East"], 3.3, delta=0.2)
        self.assertAlmostEqual(playtest_report.camping(attempt)[2][0], 10.5, delta=0.3)


    def test_what_he_was_doing_before_a_hit(self):
        play = Play(walkers=["Walker1"])
        play.action = "RAISING"
        play.stand(2)
        play.add("hurt", hearts=2, by=["Walker1"], at=[0, 0, 0], facing=0)
        play.end("quit")
        self.assertIn("in the second before he stood still; lantern", play.report())
        play.lines.insert(5, dict(play.lines[4], f=60))
        self.assertIn("stood still and was raising", play.report())


class FormatTest(unittest.TestCase):
    def test_a_killed_game(self):
        play = Play()
        play.stand(3)
        text = play.report('{"t":3.1,"f":18')
        self.assertIn("no proper end", text)
        self.assertIn("1 lines could not be read", text)
        self.assertIn("cut off after 0:03.0", text)

    def test_a_raised_lantern(self):
        self.assertIn("no state of that name", Play().report())
        play = Play(states={"lantern.state": ["CARRIED", "RAISED"]})
        play.lantern, play.radius = "RAISED", 3.0
        play.stand(0)
        play.stand(3)
        play.end()
        text = play.report()
        self.assertIn("Raised lantern: 3.0 s (100% of the time)", text)
        self.assertIn("wasn't lying on the ground: 3.0 s", text)

    def test_a_recording_without_a_room(self):
        play = Play()
        play.lines = play.lines[:1]
        self.assertIn("No room was played", play.report())

    def test_the_map_is_valid(self):
        play = Play(walkers=["Walker1"])
        play.throw_to(1, 3, 3)
        play.go(4, 4)
        play.add("hurt", hearts=2, by=["Walker1"], at=[4, 0, 4], facing=0)
        play.add("fall", at=[4, 0, 4])
        play.end("left")
        with tempfile.TemporaryDirectory() as folder:
            drawing = xml.dom.minidom.parse(str(write_map(play.read().attempts[0], folder)))
        texts = [node.firstChild.data for node in drawing.getElementsByTagName("text")]
        for text in ("Test room, try 1: left after 0:04.1", "start", "left", "hurt 0:04.1", "fell 0:04.1", "Walker1", "1"):
            self.assertIn(text, texts)


if __name__ == "__main__":
    unittest.main()
