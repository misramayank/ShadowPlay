# Spec 0.2 (source of truth)

Numbers are in `BalloonGame.Tuning`.

1. Balloons, fast balloons, giants and bubbles float up. The shadow of a hand or arm near one pops it, even in front of the head. The head, body and legs don't count unless a phone setting turns them on.
2. A giant takes three hits, bouncing away and shrinking, and drops five vehicles. Other balloons drop one; bubbles none.
3. Vehicles fall, bounce off his shadow and the ground, land on their wheels, and fade after 9 s.
4. New balloons start away from his shadow, so he reaches for them.
5. The bar at the top fills with pops: bubble 1, balloon 2, giant 4, full at 30.
6. A full bar starts a 6 s party (rainbow, many small balloons) and adds a piece to the fire truck jigsaw. The fourth piece finishes it and the fire truck drives across.
   Fourteen kinds of vehicle drive by, both ways. A touch makes one hop, honk and drop a small vehicle (the fire truck sprays water). Racers take 2 touches, mid-size ones 3, big ones 4. He must let go between touches (or hold on for 1.4 s), and each touch makes it 20% faster.
   Up to four are on the road at once, with up to seven balloons and bubbles above.
7. Missed things drift away with no penalty. Nothing flashes.
8. Calm mode: slower and fewer, no giants, fast balloons or parties.
9. Play pauses when the child leaves the safe spot, if one is set, and resumes when he comes back.
10. Light on a face turned towards the projector is blacked out, with soft fades. Nothing is drawn while he faces the wall.

## Calibration
1. Empty room: 9 dots map the camera to the picture; LiDAR measures the wall.
2. The projector's position is guessed: centred on the picture, level with the phone, at the measured throw ratio.
3. Optional: a grown-up covers 4 dots with a fist's shadow. The lines from dot through fist meet at the projector. The result is saved relative to the picture.
Rescan whenever the phone or projector moves, or the app restarts.

## Jigsaw
1. The board sits in the middle, from the height he reaches regularly down to 0.96. One loose piece waits beside it, left and right in turn.
2. A hand's shadow picks the piece up and carries it. If tracking loses the hand, the piece waits a second before it is let go.
3. Any other touch of an arm's shadow nudges the piece towards its place.
4. Close to its place, it snaps in. It cannot be put in the wrong place.
5. A finished picture brings a rainbow and a truck, then the next picture. Six pieces after four puzzles.
