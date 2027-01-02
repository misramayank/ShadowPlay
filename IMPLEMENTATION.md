# Implementation log

## 0.1 Tracking test
- LiDAR camera, body tracking, calibration, projector window, phone controls, plain balloons.
- The projector is located by covering dots with a fist's shadow. That was a chore, so its position is now estimated from the picture and the phone, and the dots are optional.
- A head blackout flickered over the shadow. It now only covers faces turned to the projector, with soft fades.
- Hands were lost about a quarter of the time. LiDAR still saw the child, so the whole shadow now counts.
- The phone ran hot. Body tracking runs every other frame; the shadow is measured on every frame.

## 0.2 Physics and scenery
- Falling vehicles that bounce off the shadow, bubbles, giants, the bar, parties, music and sounds.

## 0.3 Jigsaw
- Laid out from the reach measured during play (`Reach`).

## 0.4 Traffic
- Fourteen vehicles on the road, in the same game as the balloons.
- The game buttons ignored taps on the phone, probably because the panel was rebuilt every frame. Live values now sit in their own small views.

## 0.5 Hands and arms only
- With the whole shadow counting, heads popped things by accident. `BodyShape` now sorts LiDAR points into arms and the rest. Toys still bounce off the whole shadow.

## 0.6 Nudged phone and lost hands
- A nudged phone spoils the scan. `PhoneWatch` notices and asks for a new one. `turned=` in the log is the angle since the scan.
- The jigsaw dropped pieces whenever the hand was lost. Now his whole shadow keeps a piece moving for a few seconds after a hand had it.

## 0.7 Draw
- `DrawGame`: pots, painting, a rainbow brush and a clear button on the phone.
- Reaching for a side pot put the tracked hand past the picture's edge, so nothing was picked. Pots moved in, reach past the edge, and answer to any shadow.

## 0.8 Bigger puzzles
- 4 or 9 pieces (9 by default) on a larger board. The number is chosen on the phone instead of growing by itself.

## 0.9 Snow and lag
- `SnowGame`, for Christmas. It uses the whole shadow, which is seen far more often than hands.
- Tracking delay went from 60 to about 250 ms, probably frames queueing. Old frames are now skipped; `wait=` and `skipped=` in the log show it. Play on a Release build: Debug is much slower.

## 0.10 Carols
- `Carols` plays four traditional songs in turn in the snow game, in place of the engine's made-up music.
- The snow picture changes its layout every round. With old frames skipped and a Release build, tracking delay is back to about 68 ms.

## 0.11 Gifts and Santa
- Gifts open to a toy car, and Santa flies across the top (`SantaArt`).

## 0.12 Power
- `Presence` slows tracking and drawing when nobody is there. `battery=` in the log shows the level, with a `+` when plugged in. Not measured yet.

## 0.13 Scans that fail, and Zoom
- Scans failed when the bottom row of dots fell on furniture, or when something near the wall got brighter after the scan began. `DotFinder` and `fitIgnoringStrays` handle both, and the log now has a line for each dot.
- Santa only flies over a finished snow picture, and sometimes drops a gift.
- `ZoomGame`: a fast game.

## 0.14 Race
- `RaceGame` and `RaceArt`, after the old console racers. The road itself moves sideways, so he walks along with it. The car sits high in the picture, above his shadow.
- Crashing is part of the fun, so there are five ways to do it and things to crash into.

## 0.15 Smash
- `SmashGame` and `SmashArt`. The hammer head is drawn well past the hand, so it lands on the wall.

## 0.16 Ramps and places
- Crashing is half the fun, but only bad driving led to it. Ramps make staying on the road lead to the biggest crash.
- The race goes through five places, one per gate. Big things beside the road are pictures (`design/art/race_*.png`), except on the beach and in the countryside; the things to crash into are drawn in code, so their pieces can fly.

## Notes
- Pictures were generated with OpenAI's image tool through Codex. Sources are in `design/art`; `design/make_assets.py` makes the app's versions.
