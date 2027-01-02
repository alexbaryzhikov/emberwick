# Emberwick: game design

Solo entry for Asmongold's AI Game Jam 2027. Written January 1, 2027, after the jam's start.
Items marked **(proposal)** are suggestions nobody has settled yet. Change them freely.

## The game in one line

A stubborn little lamplighter throws a lantern that brings back whatever its light touches, and wakes a forgotten island one cozy place at a time.

## Why this game

The feeling to protect is Little Big Adventure's: approachable, a charismatic hero and islanders, a clear objective, and a fair challenge rewarded with story and a new cozy place. It uses few mechanics, all pleasant, and is neither repetitive nor trivial.

**When something has to be cut, charm stays and content goes.**

| Goals | Not in this game | Would make it a failure |
|---|---|---|
| Understood within 10 seconds of a trailer | Shops, crafting, XP, stats | Gloomy or lonely mood |
| Finished in about 20 minutes | Dialogue trees, side quests | The same puzzle or fight twice |
| Warm, funny, slightly odd | Jumping, combos, weapon choice | Controls that need explaining |
| Something new in every area | Multiplayer, voice acting | Losing more than a minute of progress |

## Controls

| Action | Mouse and keyboard | Gamepad |
|---|---|---|
| Face | Mouse cursor | Right stick |
| Walk forwards / backwards | W / S, or up / down arrows | Left stick up / down |
| Step left / right | A / D, or left / right arrows | Left stick left / right |
| Throw (hold to aim farther) / recall | Left mouse button, or Space | A |
| Lift the lantern (hold) | Right mouse button, or left Shift | Left trigger |
| Talk, pick up, use | E | X |
| Restart the room | R | Back |
| Back to the room list | Esc | Start |

The prototype opens on a list of test rooms. Pointing at a room with the mouse chooses it and a click starts it. Up and down choose too, and Space or A starts the room.

The hero always faces the cursor: the spot on the ground under it, at the height of his feet. He turns at once, walking or aiming. Within 0.4 m of his feet the cursor doesn't turn him, so he never spins. On a gamepad the right stick points him across the screen, and he keeps his heading when it's let go. Whichever device was used last decides.

Walking follows the hero, not the screen: forwards is always where he faces. He walks and steps sideways at 5 m/s, also diagonally, and backs up at 2.5 m/s. He starts and stops at once.

The camera never turns. It stays with the hero and leans towards the cursor, in proportion to the cursor's distance from the centre of the screen, so the whole throwing range can be reached in every direction. Only the lean is smoothed, along with the way back after a fall. With a still mouse the view is still, and he walks in straight lines, sideways too.

The lantern flies in the direction the hero faces. Holding the button shows where it will land. While it's held, the hero stands still and still faces the cursor.

The longer the button is held, the further he leans back and the higher he draws the lantern up behind him. At full strength, after 0.8 seconds, he trembles with the strain. Letting go whips the lantern out of his hand within a tenth of a second, towards the spot that was marked at that moment. He follows through and straightens up, and can already walk again. Pressing again before the lantern lands does nothing.

Lifting the lantern takes 0.2 seconds: he bends into it, swings it up a little past its place and stands proudly, leaning back. The light comes on when it's up and goes out the moment the button is let go, and he can walk again at once.

- He can lift it only while he carries it, stands on the ground and isn't throwing. While it's up he still faces the cursor, and the throw button does nothing.
- If he's hit, he keeps holding it up. A restart or a defeat ends it.
- If the ground under him exists only in the dark, it vanishes and he falls. The light goes out as he drops, and he returns to the last safe spot as after any fall.
- After a restart or a fall, the button has to be pressed again. Pressed while the lantern is on its way back, it lifts the lantern as soon as it's caught.

## The lantern

1. **Carried, it only glows.** Nothing changes around you.
2. **Landed, it remembers.** Within 4 m, the world is as it used to be.
3. **Lifted, it remembers too.** Held over his head, it lights the same 4 m around his feet, by the same rules. He can't walk meanwhile, so it's for looking around: finding hidden things without throwing and recalling all the time.
4. **Recall always works**, from anywhere, so you can't get stuck. It starts slowly, speeds up into the hand, and the hero gives a little as he catches it.
5. It can't pass through solid objects. Over a drop, it turns around in the air above the marked spot and returns to your hand.
6. **It settles into resting spots.** Landing within 1 m of a marked spot, such as the top of a pillar, snaps it to the centre. Puzzles that need exact placement use these.
7. **It has weight.** It's thrown overhand and falls under constant gravity, so farther throws leave faster and take longer. The light comes on at first contact, exactly where the marker was. The small bounce after that is only for show.

Everything in the world is one of three kinds:

| Kind | In the light | Outside it | Examples |
|---|---|---|---|
| Past only | There | Gone | Bridges, locked gates |
| Present only | Gone | There | Rubble, floodwater, fog |
| Both | There | There | Ground, walls |

**The light helps and hinders at once.** It rebuilds the bridge and also the locked gate behind it. Most puzzles come down to where to put the light and when to take it away.

Fairness rules:
- An object switches as a whole when its anchor point is in the light. Long things, such as bridges, are built from short segments with one anchor each.
- Objects form or dissolve completely, sweeping out from the lantern. Anything solid is fully visible, even the parts beyond the light's edge.
- Nothing becomes solid while the hero is standing in it. It waits until they step out.
- Falling costs no heart. You return to the last safe spot.

## Fights

Grey islanders are people the fog has turned to stone. You wake them; you don't kill them.

- In the light they stand still, harmless and confused. After **3 seconds** in the light, they wake for good.
- They won't walk into the light, landed or lifted. They circle its edge to get near you, so you have to land it on them.
- A lunge that has already started still hurts, even inside the light. Standing beside the lantern isn't safe.
- **The light only catches a lunging Grey if it lands on it.** After a hit, or a miss that ends in light it wasn't caught by, the Grey springs back to where the lunge began. Waiting beside the lantern for them to lunge into it doesn't work, and neither does standing still with the lantern up.
- While the lantern is out you have nothing to defend yourself with. With two Greys, you wake one while dodging the other.
- They come from different sides, so one throw rarely catches two. They take turns: a new attack starts at most every 1.1 seconds, by whichever has waited longest, and never during the second of grace after a hit.
- The hero has **3 hearts**. Losing all of them restarts the current room at once.
- Two enemy types: the **Walker** (as fast as the hero, lunges) and the **Thrower** (keeps its distance, throws stones).

**The Walker keeps up with a running hero** and doesn't waste a lunge on one who is out of reach. It lunges at where the hero is heading, so the way out is to change direction when it winds up. Within its reach, running on in the same direction or backing away gets him hit.

Every lunge can be dodged:
- The Walker leans back and its whole body turns pale before it lunges. It settles on a direction a quarter of a second into that.
- From the first sign to the touch takes about 0.8 seconds or more, however close it is, and 0.2 seconds more if a wall blocks the hero's way to either side.
- The same 0.2 seconds are added when there's a drop on either side of the hero.
- It never starts to wind up off screen, and calls it off if the camera moves away from it.

**Walkers only stand on ground that's the same with and without the light.** To them a remembered bridge is always a gap, and rubble always stands in the way, even while the light says otherwise. So nobody is left hanging when a bridge goes, or stuck when rubble comes back.
- A lunge can cross a gap, or the spot where rubble used to be. If it would end there, the Walker springs back to where it began.
- When a Walker can't reach the hero from its island, it hops to a closer one, up to 7 m away. A hop never hurts, so it isn't announced.
- They leave a falling hero alone.

The first fight is 20 × 20 m, and the light covers about an eighth of it. The other fights vary the size, the layout and the number of Walkers, and set the time between attacks (`attack_interval`), the pause after a miss (`recovery_time`) and how far they spread out (`spacing`) per room.

## Test rooms

Grey-box rooms for the week 1 prototype, to be played side by side from the list the game opens on. To add one, add a line to `PUZZLES` or `FIGHTS` in `src/room_list.gd`.

| Room | Size | Idea |
|---|---|---|
| Harbour gate | 5 × 28 m corridor | The light rebuilds the bridge and the locked gate behind it. Cross, then recall. |
| Airlock | 7 × 7 m | Light clears the rubble but locks the gate. Step in between, then recall. |
| Islands | 28 × 31 m | Each recall takes away the bridge behind you. The goal is in sight from the start, and the shortest way to it is a dead end. |
| Good dark | 9 × 47 m | Some floors exist only in the dark, so the light has to land far enough from your feet. |
| Through the gap | 13 × 15 m, walled | The resting spot can only be reached through two openings that line up from one place. |
| Narrow reach | 6 × 12 m | Four resting spots. Only one lights the whole bridge and not the gate. |
| First fight | 20 × 20 m | One Walker, then two. Waking all three opens the exit. |
| Ring | 18 × 18 m, with a 7 m block in the middle | Two Walkers, then two more. They come round both sides, and the far side is out of view. |
| Vanishing cover | 16 × 16 m | Rubble blocks lunges and the lantern, but the light removes it. Three Walkers, then one. |
| Alley | 5 × 24 m | Two Walkers, one from each end, then two more. One throw lights the whole width. |
| Broken pier | 21 × 21 m, five islands | The light is the weapon and the floor: it rebuilds the bridges, and recalling it takes them away. One Walker, then three more, who leap the gaps. |
| Great square | 30 × 30 m | Five Walkers at once. The light covers under 6% of the floor, so it matters whom you wake first. |

A running hero crosses gaps of up to 0.95 m, so a gap that has to stop him needs at least 1.2 m.

## Playtest recordings

The game records every playtest by itself when it's started from the project, in the editor or with `godot --path .`. Nothing shows on screen. Each launch writes one file to `user://playtests/`, on a Mac `~/Library/Application Support/Godot/app_userdata/Emberwick/playtests/`, named by date and time. A crash loses at most the last second.

**Exported builds record nothing**, so the jam build doesn't either. Tests, headless runs and runs with `-s` don't record. The files never leave the computer and stay out of git.

Each file is JSON Lines. The first line gives the game version, the machine, the input actions, the column names and the meaning of every event. After that:
- every attempt in a room, with its time and how it ended: finished, defeated, restarted, left or quit
- about 10 samples a second of the hero, lantern, light, cursor and Walkers
- every press and release, throw, landing, recall, lost heart, fall, Walker state change and waking, at the exact physics frame

States and input actions are read from the game, so new ones appear without changes. A new kind of enemy has to be added to `src/playtest_recorder.gd`.

To read them:

| Command | Shows |
|---|---|
| `python3 tools/playtest_report.py` | The newest recording in which a room was played |
| `python3 tools/playtest_report.py --all --room "great square"` | One room in all recordings |
| `python3 tools/playtest_report.py --map build/maps` | Also one map per attempt, as SVG |

The report shows times, walking, throws, lost hearts, long pauses and repeated throws. For fights it also shows signs of one-trick play: circling, camping in one spot and staying on one island. `python3 tools/test_playtest_report.py` tests the report itself.

## Story (proposal)

Emberwick is the island. A grey fog has made it forget itself. Places fell apart and people turned to stone mid-sentence. **The objective never changes: relight the lighthouse.** It's visible from almost everywhere.

At the top, you learn the Keeper put the light out himself. He had lost someone, and forgetting hurt less. The boss fight is waking him. The ending says that remembering hurts, and is worth it.

**The hero** is small, round-coated and stubborn. He never speaks; he taps his foot, sighs at locked doors and hugs the lantern when idle.

| Islander | Quirk | Gives you |
|---|---|---|
| Harbourmaster | Insists he was only resting his eyes | Harbour key |
| Baker | Worried about bread she left in the oven, years ago | Warm bun (one extra heart) |
| Twins | Can't agree what year it is | Market crank |
| Miller | Talks only to her windmill | Hook, to hang the lantern on moving things |
| The Keeper | Doesn't want to be woken | The ending |

## The 20 minutes

| Area | Time | New idea | Reward |
|---|---|---|---|
| 1. Harbour | 4 min | Throw, recall, light removes as well as adds | Harbourmaster wakes, the inn lights up |
| 2. Flooded market | 6 min | Light drains water; first Walkers | Market square reopens, music starts |
| 3. Windmill hill | 6 min | Lantern rides on moving things; Throwers | The mill turns, the lighthouse path opens |
| 4. Lighthouse | 4 min | Everything together; the Keeper | The whole island lights up |

Lantern upgrades: a **wider light** after the market and the **hook** at the mill. Key items: harbour key, market crank, hook, lighthouse key.

The jam requires at least 15 minutes. Aim for a typical first run of 20, with no first-time playtester finishing in under 15.

## Look and sound

**A handmade miniature world.** In the present, the island is unpainted grey clay in soft fog. In the light, the same models are painted, lit and alive. The lantern paints the world back in.

Chunky shapes, soft shadows and a fixed angled camera. The edge of the light is the signature effect: clay turns to paint behind a thin glowing rim.

### Characters: after Shaun Tan

Study the small sculpted figures in *The Singing Bones*.

- One big, simple silhouette each, recognizable as a black shape at game size.
- Tiny or barely marked faces. Feeling comes from posture, head tilt and timing.
- Slightly strange proportions, always gentle, never creepy.
- Hand-shaped surfaces: soft dents and uneven edges, no fine detail.
- One object tells you who someone is, such as the Baker's tray or the Miller's sail.
- Grey islanders are the same figures without paint, frozen mid-gesture. Waking adds colour and movement.

### Colour: after John Atkinson Grimshaw

Study his dusk streets and harbours: cold, damp air with a few glowing windows.

- Always dusk. Cool blue-green shadows, misty distance, wet ground that catches the light.
- **Warm light means remembered.** Nothing in the grey world is amber or orange, including menus and pickups.
- Warm areas stay small until an area wakes. Then the windows light up one by one.
- The lighthouse is the last and largest warm light in the game.

Starting palette **(proposal)**, to be tuned in the engine:

| Use | Colour |
|---|---|
| Deep shadow | `#16211F` |
| Dusk sky and water | `#3A4F4C` |
| Fog | `#8A9A94` |
| Grey clay | `#A3A59E` |
| Painted wood and stone | `#7A5A3C` |
| Window glow | `#F0B54A` |
| Lantern core | `#FFE2A0` |

### Keeping it consistent

- Flat colours and soft bevels. No detailed textures.
- One shared clay material for everything, including AI-made models.
- Dusk must not mean hard to see. Paths, drops and enemies have to read in a greyscale screenshot and in a compressed video at phone size.
- Both artists are references for mood and technique. Don't copy a specific figure, painting or composition, and don't put artists' names in AI image or model prompts. Describe the qualities above instead.

### Sound

- Sound follows the light: music and voices exist inside it, wind outside it.
- Waking a place is the big reward: people step out and the music fills in.

### First art test

Week 1 stays in grey boxes. At the start of week 2, make one house and one islander in both versions, then throw the lantern at them. Settle the material, palette and light edge there before making anything else.

## Approaches considered

| Option | For | Against |
|---|---|---|
| **Godot 4.8 (chosen)** | Level editor, lighting, physics and animation built in. Text files Claude Code can edit. Exports to Windows from a Mac. | Its browser build is limited to a simpler renderer. |
| Three.js | Full control, opens from a link, easy for Claude Code to check | You'd build the editor, physics and animation setup yourself |
| Unity | Most assets and tutorials | Heavier, and harder for Claude Code to work on |

**Submit a Windows build on itch.io.** It gives the best graphics, and a Godot browser build needs a web server, so reviewers couldn't simply unzip and open it.

Technical decisions: GDScript, Forward+ renderer, 1920×1080. On a Mac the window opens at 3456×1944, to suit the development screen. Target 60 fps on an ordinary gaming PC, with a low-quality setting for weaker ones **(proposal)**.

## Jam rules that shape the build

- Deadline: **January 29, 2027, 06:59 Berlin time** (January 28, 23:59 Central).
- At least 15 minutes of gameplay, with a clear beginning and ending.
- One free ZIP as the only upload on a public itch.io page dated January 1, 2027 or later.
- ZIP limits: 512 MiB compressed, 2 GiB unpacked, 512 MiB per file, 10,000 entries. No nested archives, passwords or installers.
- Trailer on YouTube or Vimeo: 60 seconds at most, with at least 30 seconds of unedited gameplay. No links or QR codes in it.
- A cover image, credits, controls, and every AI tool used. Keep `docs/ai-and-assets.md` current.
- Rights to everything included. No Asmongold name, face or voice. No Little Big Adventure names, characters or assets.
- Don't share builds or ask for playtests in the jam Discord, including by DM.

Source: https://joinaigamejam.com/#/rules, read January 1, 2027. Check again before submitting.

## Four weeks

| Dates | Goal | Done when |
|---|---|---|
| Jan 2–7 | Grey-box prototype | Three playtesters from outside the jam Discord have tried it: most throw the lantern for fun, 2 of 3 solve the gate unaided in under 3 minutes, and 2 of 3 want another fight. If the fight fails, go puzzle-only. |
| Jan 8–15 | All four areas playable in rough form | You can play from start to ending |
| Jan 16–22 | Art, sound, characters, balance | Five people have finished it |
| Jan 23–26 | Trailer, page, Windows testing | The ZIP runs on someone else's PC |
| Jan 27–28 | Submit on the 27th, then buffer | The entry shows as submitted |

**Cut in this order if time runs short:** Thrower enemy, twins, warm bun, the hook and its puzzles, the boss fight (becomes a final puzzle). Don't cut the hero's animation, the light's edge effect or the wake-up moments.

## Main risks

| Risk | How we find out early |
|---|---|
| Fights aren't fun | Prototype one by Jan 7. If it fails, go puzzle-only. |
| Too much content for one person | Areas are built in order, rough first. Review on Jan 15. |
| The jam's file scan dislikes Godot's `.pck` file | Submit on January 27, which leaves a day to repackage |
| Breaks or runs badly on Windows, and there's no PC at hand | GitHub starts every build on Windows. Test on a borrowed or rented PC by January 7, then weekly. |
