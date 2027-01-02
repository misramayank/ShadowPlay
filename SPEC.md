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

## Music
Jingle Bells, Deck the Halls, We Wish You a Merry Christmas and Silent Night play in turn in the snow game only; the other games have their own music. Uncovering a snow picture starts Jingle Bells.

## Saving power
When nobody has been in front of the wall for 10 s, tracking drops to 5 looks a second and drawing to 30 frames. The first movement or person brings both back.

## Calibration
1. Empty room: 9 dots map the camera to the picture; LiDAR measures the wall. Anything lit in more than one picture is not a dot. Up to two stray dots are ignored, or the whole bottom row, which can land on furniture.
2. The projector's position is guessed: centred on the picture, level with the phone, at the measured throw ratio.
3. Optional: a grown-up covers 4 dots with a fist's shadow. The lines from dot through fist meet at the projector. The result is saved relative to the picture.
Rescan whenever the phone or projector moves, or the app restarts. The phone's motion sensor notices a turn of more than one degree that lasts a second, and the phone asks for a new scan. Sliding it without turning goes unnoticed.

## Jigsaw
1. The board sits in the middle, as big as fits while a hand at his regular reach can still place the top row. One loose piece waits beside it, left and right in turn.
2. A hand's shadow picks the piece up and carries it. If tracking loses the hand, any part of his shadow on the piece keeps it gliding to its place for 4 s; untouched, it is let go after a second.
3. Any other touch of an arm's shadow nudges the piece towards its place.
4. Close to its place, it snaps in. It cannot be put in the wrong place.
5. A finished picture brings a rainbow and a truck, then the next picture. The phone sets 4 or 9 pieces (9 at first) and remembers it.

## Draw
1. Pots sit low at the sides: red, orange, yellow and rainbow on the left; green, blue and purple on the right. The rainbow pot paints all six colours side by side, with red on top. Any part of his shadow on a pot picks it, head included, once per touch; the chosen pot is bigger. Anywhere down a side means the nearest pot there, even past the edge of the picture. A tracked hand wins over the rest.
2. A hand anywhere else on the picture paints. If only an arm is seen, its furthest point paints; failing that, the top of his shadow does.
3. Lines carry on through tracking gaps of up to 0.8 s and break on big jumps.
4. Holding a shadow on the wipe button at the top of the right side for 2 s, while its ring fills, wipes the wall. "Clear the drawing" on the phone does it at once. Very old paint goes first when there is a lot.

## Snow
1. Snow covers a Christmas picture: a tree, a snowman, presents and a big vehicle, the tow truck first. Any part of his shadow sweeps it away, and it stays away.
2. Only the lower half counts. Once 80% of that is clear, the rest melts, Jingle Bells plays and the vehicle drives off.
3. Touching an uncovered gift pops its lid, and a toy car hops out and drives off. Each opens once a round, before or after the picture is finished.
4. A tiny Santa with a sleigh and three reindeer crosses the top once the picture is revealed, never over the snow. On about one flight in three he drops a gift, which opens like the others.
5. Then it snows again over the next vehicle. The tree, snowman and vehicle change places every round, the vehicle never stays put, and it can face and leave either way.

## Zoom
1. Cars whizz along three roads in the lower half of the picture, either way. Racers come most often.
2. A car that meets any part of his shadow leaps, flips once and boosts away trailing coloured dots. It must leave his shadow before it can leap again.
3. Cars start at 0.5 picture heights a second. Each leap makes the next ones a little faster, up to 1.1. After 7 s without a leap they ease off again.
4. Twelve leaps start a 7 s rush with a rainbow and many more cars. Missed cars just drive on.
5. Calm mode: slower, fewer cars, no speeding up and no rush.

## Race
1. A racing car seen from behind drives along a winding road. It goes to where the middle of his shadow is, left or right.
2. Off the road it crashes one of five ways (a flip, head over heels, a spin, a bouncy roll or a splash in a pond), then hops back to the middle. It turns the other way each time. It keeps to the road for 0.8 s, then can crash again.
3. It starts at 1.5 car distances a second and reaches 2.2 after a minute without leaving the road.
4. Every 45 car distances it drives under a striped gate with a chime.
5. When his shadow leaves, the car rolls to a stop. It drives off again when he is back. If he leaves past the side of the picture, the car goes that way and crashes.
6. Hay bales, painted tyres and piles of leaves stand beside the road. They burst when the car clips them or crashes into them.
7. Every 17 to 24 car distances a ramp stands on the middle of the road. Driving over it, the car flies for 1.1 s, always comes down on the road, and tumbles one of four ways (no pond). Keeping to the edge misses the ramp. This crash doesn't undo the speed built up in 3.
8. Each gate leads to a new place: countryside, city, farm, construction site, beach, and round again. Picking Race starts a new race in a random place, never the same as last time. The ground, the horizon and what stands beside the road change.
9. In the city he crashes into bins, which throw their rubbish about, and fire hydrants, which spray water. On the construction site there are cones and tyres, on the farm hay and leaves, and on the beach sandcastles and buckets.
10. Calm mode: slower, with a wider road.

## Smash
1. Three things stand on the wall: of a window, an ice block, a crate, a brick wall and a flower pot.
2. A big toy hammer grows out of his hand's shadow, leaning away from his body. If no hand is seen, it sits on the furthest point of his arm, or the top of his shadow.
3. Near a thing, the hammer strikes by itself, every 0.6 s while it stays there. Each blow adds cracks where it lands. The third breaks the thing, and a toy car hops out and drives off.
4. A different thing takes its place after 2.4 s. Eight broken things bring a rainbow.
5. Calm mode: slower strikes and no rainbow.
