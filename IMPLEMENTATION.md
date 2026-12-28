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

## Notes
- Pictures were generated with OpenAI's image tool through Codex. Sources are in `design/art`; `design/make_assets.py` makes the app's versions.
