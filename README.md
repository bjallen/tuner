# Tuner

A macOS tuner for brass and woodwind players: **euphonium, trumpet, French horn, trombone and clarinet**.

- **Gauge**: a ±50¢ arc that glows green inside your tolerance (default ±5¢).
- **Strobe band**: drifts left when you're flat, right when sharp, and stands still when you're dead on. It shows errors too small for the needle to show.
- **Pitch trail**: the last 10 s of cents vs time, marked with a note name at each change. Use it for long tones: it shows scoops, drift and wobble.
- **How to play the note you're on**:
  - *Euphonium, trumpet*: suggested valves (euphonium: 3-valve, 4-valve or 4-valve compensating).
  - *French horn*: valves plus the B♭-side thumb valve on a double horn (or single F).
  - *Trombone*: slide position 1–7 on a slide graphic, with alternates and the F-attachment trigger.
  - *Clarinet*: register (chalumeau, throat tones, clarion, altissimo).
  - Brass notes also show their *textbook* intonation tendency: the harmonic-series deviation (5th partial ≈ −14¢, etc.) and valve-combination sharpness, with what to do about it ("extend the 3rd-valve slide", "bring the slide in a little").
- **Long-tone steadiness**: the standard deviation of pitch over the last 1.5 s of a held note.
- **Tendency map**: one column per note across the instrument's range. The bar is *your* average deviation this session and the gold tick is the textbook tendency. Hover a column for details.
- **Drone**: a soft reference tone on any note (⌘D). It defaults to each instrument's tuning note. Wear headphones so the tuner only hears you.
- **Note names**: written for your part by default (trumpet and clarinet in B♭, horn in F) or concert pitch. Trombone and euphonium can also use treble-clef B♭.
- **Other settings**: A4 from 430 to 450 Hz and a choice of input device. On multi-input interfaces such as the Scarlett, it analyses whichever of inputs 1 and 2 is louder.

Pick the instrument in the header. The instrument type (valves, double or single horn, F attachment), tolerance and A4 are in Settings (⌘, or the gear button).

## Build

Requires Xcode 26+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen). To sign with your own team, create `Config/Local.xcconfig` containing `DEVELOPMENT_TEAM = <your team ID>`.

```bash
xcodegen generate
xcodebuild -project Tuner.xcodeproj -scheme Tuner -configuration Release -derivedDataPath build build
open build/Build/Products/Release/Tuner.app
```

Core tests (pitch detection for each instrument's range and timbre, fingering and position charts, stabiliser, tendency stats):

```bash
cd TunerCore && swift test
```

## When a reading looks wrong

Choose **Tuner ▸ Save Diagnostic Clip** (⌥⌘S) right after the misread. It saves two files to `~/Downloads` and reveals them in Finder: a WAV of the last 5 s of raw input (every channel the interface exposes) and a `.txt` log of what the detector heard. The clip can be replayed through `PitchDetector` to reproduce the problem.

## Developer flags

- `--demo`: feed a scripted synthetic performance through the real analysis pipeline instead of the mic.
- `--instrument <euphonium|trumpet|frenchHorn|trombone|clarinet>`: start on that instrument.
- `--snapshot <path.png>`: render the main view with sample data and exit. The app is sandboxed, so the path must be inside `~/Library/Containers/com.fourthvalve.tuner/Data/`.

## How it works

`TunerCore/PitchDetector` is a YIN estimator vectorised with vDSP. It uses a 2048-sample window and a lag range set per instrument (30 Hz for trombone and euphonium pedals, up to 2.1 kHz for clarinet altissimo), with parabolic interpolation on the difference function, and it measures within 1¢ from 41 Hz to 1.2 kHz on synthetic brass tones. A harmonic-lock guard handles close-miked brass, where the 3rd harmonic is often louder than the fundamental. Without it, plain YIN can read concert B♭ as F. The guard compares the candidate period against its family of multiples, using interpolated dip depths so high notes aren't pushed down an octave. A noisy-input fallback walks back down to the shortest period. `RealisticSignalTests` reproduces the failure with room-reverb tones and includes a guard-off control test. A new estimate arrives about every 21 ms. `PitchStabilizer` takes a 5-frame median, applies note hysteresis (±62¢, confirmed by 3 frames before switching notes), smooths the cents with an EMA and tracks how long each note is held. The app icon is the SF Symbol `tuningfork`, rendered into an Icon Composer `AppIcon.icon`.
