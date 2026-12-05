# Tuner

A macOS tuner built for the euphonium.

- **Gauge**: a ±50¢ arc that glows green inside your tolerance (default ±5¢).
- **Strobe band**: drifts left when you're flat, right when sharp, and stands still when you're dead on. It shows errors too small for the needle to show.
- **Pitch trail**: the last 10 s of cents vs time, marked with a note name at each change. Use it for long tones: it shows scoops, drift and wobble.
- **Fingering panel**: the suggested valves for the note you're playing (3-valve, 4-valve or 4-valve compensating), which partial it's on, and its *textbook* intonation tendency. That tendency is the harmonic-series deviation (5th partial ≈ −14¢, etc.) plus valve-combination sharpness (1‑3, 1‑2‑3, 2‑4… without compensation).
- **Long-tone steadiness**: the standard deviation of pitch over the last 1.5 s of a held note.
- **Tendency map**: one column per note from pedal B♭1 to B♭5. The bar is *your* average deviation this session and the gold tick is the textbook tendency. Hover a column for details. The "This session" card lists your worst notes.
- **Drone**: a soft reference tone on any note (⌘D). Wear headphones so the tuner only hears you.
- Concert (bass clef) or treble-clef B♭ note names, A4 from 430 to 450 Hz, and a choice of input device. On multi-input interfaces such as the Scarlett, it analyses whichever of inputs 1 and 2 is louder.

## Build

Requires Xcode 26+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen). To sign with your own team, create `Config/Local.xcconfig` containing `DEVELOPMENT_TEAM = <your team ID>`.

```bash
xcodegen generate
xcodebuild -project Tuner.xcodeproj -scheme Tuner -configuration Release -derivedDataPath build build
open build/Build/Products/Release/Tuner.app
```

Core tests (pitch detection, fingerings, stabiliser, tendency stats):

```bash
cd TunerCore && swift test
```

## When a reading looks wrong

Choose **Tuner ▸ Save Diagnostic Clip** (⌥⌘S) right after the misread. It saves two files to `~/Downloads` and reveals them in Finder: a WAV of the last 5 s of raw input (every channel the interface exposes) and a `.txt` log of what the detector heard. The clip can be replayed through `PitchDetector` to reproduce the problem.

## Developer flags

- `--demo`: feed a scripted synthetic performance through the real analysis pipeline instead of the mic.
- `--snapshot <path.png>`: render the main view with sample data and exit. The app is sandboxed, so the path must be inside `~/Library/Containers/com.fourthvalve.tuner/Data/`.

## How it works

`TunerCore/PitchDetector` is a YIN estimator vectorised with vDSP. It uses a 2048-sample window, a lag range down to 30 Hz (for pedal tones) and parabolic interpolation on the difference function, and it measures within 1¢ from 41 Hz to 1.2 kHz on synthetic brass tones. A harmonic-lock guard handles close-miked brass, where the 3rd harmonic is often louder than the fundamental. Without it, plain YIN can read concert B♭ as F. The guard checks the candidate period's family of multiples on the raw difference function, and a noisy-input fallback walks back down to the shortest period. `RealisticSignalTests` reproduces the failure with room-reverb tones and includes a guard-off control test. A new estimate arrives about every 21 ms. `PitchStabilizer` takes a 5-frame median, applies note hysteresis (±62¢, confirmed by 3 frames before switching notes), smooths the cents with an EMA and tracks how long each note is held. The app icon is the SF Symbol `tuningfork`, rendered into an Icon Composer `AppIcon.icon`.
