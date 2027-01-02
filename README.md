# Shadow Play

A wall game for toddlers, played with their shadow.

A projector throws the game onto a wall. An iPhone watches with its LiDAR camera and works out where the child's shadow falls, so reaching out pops balloons, bounces toy trucks and moves jigsaw pieces. There is no controller to hold, nothing to wear, no score to beat and no way to lose.

| Pop | Jigsaw |
|---|---|
| ![Balloons, bubbles and a road full of trucks](docs/pop.jpg) | ![A fire truck jigsaw being put together](docs/jigsaw.jpg) |

*Simulator screenshots. The black bar is a pretend arm.*

## The games

**Pop.** Balloons and bubbles float up while fourteen kinds of vehicle drive past. Racing cars take two touches, big trucks four, and they speed up when touched. Toy vehicles tumble out and bounce off the child's shadow. Filling the bar starts a rainbow party and adds a piece to a picture.

**Jigsaw.** One big piece at a time. The shadow of a hand picks it up and carries it, and it snaps in when it is close. The puzzle sits as low as the child needs, using the reach measured while they play. Choose 4 or 9 pieces on the phone.

**Draw.** Hold a hand's shadow on a paint pot to pick a colour, then paint on the wall. The rainbow pot paints every colour at once. Hold the round arrow on the wall, or tap the button on the phone, to wipe it clean.

**Snow.** A Christmas picture hides under the snow. Any part of the shadow sweeps it away, and then the truck drives off and it snows again.

**Zoom.** Cars whizz across on three roads. One that meets the shadow leaps, flips and boosts away. They get faster as the child gets better.

**Race.** A racing car on a winding road goes left and right with the shadow. Ramps send it flying, and it crashes back down on the road. Off the road it tumbles into hay bales, bins and fire hydrants, then hops back on. The road goes through countryside, a city, a farm, a construction site and a beach.

**Smash.** A toy hammer grows out of the hand's shadow. Windows, ice and crates crack, then break, and a toy car drives out.

## What you need

- An iPhone with LiDAR (a Pro model) on **iOS 27 or later**. So far it has only been tried on an iPhone 16 Pro.
- A projector and a plain wall
- A USB-C to HDMI adapter, ideally with power passthrough
- A steady mount for the phone
- A Mac with Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen)

## Setting up the room

1. Put the phone beside the projector at about the same height, rear cameras facing the wall and USB port on the right.
2. Connect it to the projector and open the app. The projector goes black and the phone says **Projector connected**.
3. Check that the whole picture is in the camera view, and darken the room.
4. Keep everyone out of the way and tap **Scan the wall**. Nine white dots appear in turn, then the game starts.

Scan again whenever the phone or projector moves, or the app restarts. If things pop beside the shadow instead of under it, use **Fine-tune the aim** once; the result is remembered.

The phone's controls include a calm mode, music, brightness, following only the child, and a safe spot that pauses the game when the child leaves it.

### Safety

- **Stay within reach.** The game makes children jump about in a dim room.
- **Mind their eyes.** Mount the projector high or to one side if you can, and keep it as dim as works. The app blacks out faces turned towards the projector, but that lags a little and does not remove all the light.
- Keep cables, the projector and its hot vents out of reach.

## How it works

1. **Find the picture.** The camera sees nine projected dots, which map its view to the picture.
2. **Find the wall.** LiDAR measures the empty room and fits a plane to the wall.
3. **Find the projector.** Its position is estimated from the picture's size and the phone's height. Fine-tuning measures it instead: a grown-up covers four dots with a fist's shadow, and the lines from each dot through the fist meet at the lens.
4. **Find the child.** Anything nearer than the empty room did is the child. A real shadow has no depth, so it never confuses the tracking. Apple's Vision framework finds the body, so hands and arms count and the head doesn't.
5. **Cast the shadow.** Each point is projected from the lens onto the wall, which says what the shadow is touching.

Video is only used live, on the phone. It is never saved or sent anywhere. The app keeps a small text log of tracking numbers, which is overwritten at each launch.

## Building

```sh
swift test            # rules and geometry, no phone needed
xcodegen generate     # only after changing project.yml or adding files
open ShadowPlay.xcodeproj
```

To run on a phone, put `DEVELOPMENT_TEAM = <your team ID>` in a new file called `Local.xcconfig`, set your own bundle identifier in `project.yml`, and run `xcodegen generate`.

> **Note:** the project uses [`gamecore`](https://github.com/misramayank/gamecore), a small shared package for seeded randomness and procedural audio. It is private for now, so the project won't build without access to it.

The simulator has no LiDAR, so it opens a demo where you pop things by touching the small picture. Launch arguments: `-autoplay` plays with a pretend arm, and `-jigsaw` opens the jigsaw.

| Path | What it is |
|---|---|
| `Sources/ShadowPlayCore` | Game rules and shadow geometry, with no UI code |
| `ShadowPlayApp` | Camera, tracking, wall picture, phone controls, sound |
| `Tests` | Tests for the core |
| `design` | Source pictures and the script that prepares them |
| [`SPEC.md`](SPEC.md) | The rules in full |

The pictures were generated with OpenAI's image tool. The music and sounds are made in code.

## License

[MIT](LICENSE)
