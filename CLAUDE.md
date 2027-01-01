# Shadow Play: design context

## Users
A toddler facing a projected wall, with a grown-up beside them who runs it from the phone.

## Brand Personality
Gentle and physical. No score to beat, no losing, no reading.

## Aesthetic Direction
Big flat shapes on a mid-bright sky. Never a dark background: the shadow is the controller and must be visible.

## Technical Context
- Set-up: iPhone 16 Pro (LiDAR) beside a 1080p projector, wired by USB-C to HDMI. The phone is locked to landscape, USB port on the right.
- `Sources/ShadowPlayCore` is pure rules and geometry, tested with `swift test`. No UIKit or SwiftUI.
- `project.yml` is the source of truth: run `xcodegen generate` after adding files.
- The simulator has no LiDAR: it opens straight into a touch-to-pop demo.
- `CameraTracker` state is only touched on its own queue. Everything else is on the main actor.
- Things drawn at a hand's position land on the hand, not the wall. Draw rings around it.
- `Documents/tracking.log` on the phone holds one line a second of tracking numbers, never pictures.
- iOS 27 or later. The projector window comes from `.sceneAccessory { ExternalNonInteractiveAccessory { … } }`; Info.plist scene entries and scene delegates are ignored, and iOS just mirrors the phone.
- Simulator launch arguments: `-autoplay` plays with a pretend arm, `-jigsaw` opens the jigsaw, `-draw` opens drawing, `-snow` opens snow, `-zoom` opens zoom, `-race` opens the race, `-smash` opens smash.
- The repo is public: keep anything about the child or the home out of it.
