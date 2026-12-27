# My Fall Car

A 3D garage and driving game for iPhone (iOS 17+), built with SwiftUI and SceneKit on top of a
pure-Swift vehicle simulation. All gameplay logic (physics, garage assembly rules, jobs, shop,
save data) lives in the `MyFallCarCore` framework so it can be tested without a device.

In this game, your **Daily Beater** drives; the **Project Car** is the build you want. Drive the
beater to earn cash, buy parts, and install them on the project car with the correct wrench and fluids.

## Features

- **120 Hz vehicle physics** (`MyFallCar/CorePhysics`): engine with torque curve, turbo boost,
  starter, idle governor, rev limiter, misfires, cooling and oil leaks; manual clutch and gearbox;
  four-corner suspension with weight transfer; Pacejka-style tire model with wheelspin, lock-up and
  grip loss; consumables for fuel, oil, coolant and battery.
- **Garage system** (`MyFallCar/GarageSystem`): install / remove parts with dependency and slot rules
  (base part or its upgrade), 15-degree ratchet clicks per bolt with the correct wrench size, fluid
  pours from garage stock, battery charger, and a full fault report before start or drive.
- **Inventory**: garage shelves, one-slot hand, and the Daily Beater trunk. Bought parts go to the
  beater trunk when it is parked at the B&B Parts pickup pad; otherwise to the shelves.
- **Jobs and economy**: deliver parts to the shop pickup pad, complete laps, and drive distances.
- **Save file**: JSON save with a 30 second auto-save in the garage and a save when a drive ends.
- **SceneKit garage and track**: procedural car built from installed parts, bolt markers coloured by
  torque, orbit / pinch camera, procedural engine + tire audio (AVAudioEngine) and CoreHaptics ratchet
  feedback.

## Requirements

- macOS with Xcode 15 or newer (iOS 17 SDK), for the iOS app
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- Swift 5.9+ (optional, for running the core tests on Linux/macOS with SwiftPM)

## Build the unsigned IPA

### GitHub Actions (recommended)

Push to `main` or run the **Build iOS IPA** workflow manually (Actions tab → Run workflow).
The workflow on `macos-latest`:

1. generates `MyFallCar.xcodeproj` with XcodeGen,
2. runs `PhysicsTests` and `AssemblyTests` on an iOS Simulator,
3. builds the unsigned Release app (`CODE_SIGNING_ALLOWED=NO`),
4. packages `Payload/MyFallCar.app` into `MyFallCar.ipa`,
5. uploads it as the artifact **`MyFallCar-ipa`** (kept for 14 days).

Download the artifact zip, unzip it, then import `MyFallCar.ipa` into **KSign** on the iPhone and
sideload it. The app is landscape only and needs iOS 17 or newer.

### Local macOS build

```bash
brew install xcodegen
xcodegen generate
open MyFallCar.xcodeproj        # scheme "MyFallCar", run on an iPhone 13 or simulator
```

Command-line unsigned IPA build:

```bash
xcodegen generate
xcodebuild test -project MyFallCar.xcodeproj -scheme MyFallCar \
  -destination 'platform=iOS Simulator,name=iPhone 15' CODE_SIGNING_ALLOWED=NO
xcodebuild build -project MyFallCar.xcodeproj -scheme MyFallCar -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  AD_HOC_CODE_SIGNING_ALLOWED=YES
mkdir -p build/Payload && cp -R build/Build/Products/Release-iphoneos/MyFallCar.app build/Payload/
(cd build && zip -qry ../MyFallCar.ipa Payload)
```

### Core logic tests with SwiftPM (no Xcode needed)

```bash
swift test
```

`Package.swift` builds the `MyFallCarCore` sources only (Support, Data, CorePhysics, GarageSystem,
Gameplay, Track, Persistence) and runs the 35 tests in `MyFallCar/Tests`.

## How to play

**Garage (landscape, left = 3D view, right = panel):**

1. Top bar: pick the car, check its status light (green = ready, yellow = can start but has faults,
   red = cannot start), Save, Drive.
2. **Car tab**: choose a tool. Hold a fluid or the charger to pour / charge. Tap an installed part
   (in the list or in the 3D view) to show its bolts. Hold the matching wrench and tap a bolt in 3D
   for one 15° click, or use the `+`, `+6`, `−` buttons. Bolts snap green at full torque; the starter
   must be fully bolted before the engine can crank.
3. **Bag tab**: move parts between the shelves, your hand and the beater trunk. Take a part to your
   hand, then press **Install on …** in the Hand card.
4. **Shop tab**: buy parts and fluids. With the beater parked on the yellow shop pad, parts load
   into the beater trunk; otherwise they arrive on the garage shelves.
5. **Jobs tab**: see the active job, its progress and reward.

**Driving:**

- Hold **START** to crank the engine (clutch not needed in neutral). Hold **CLUTCH** and press
  **SHIFT ▲ / ▼** (or **N**) to select a gear, then give **GAS** and release the clutch. Dumping the
  clutch at idle stalls the engine.
- **LEFT / RIGHT** steer, **BRAKE** slows or reverses, **GAS** accelerates.
- Stop inside the yellow **B&B Parts** pad (job: Parts Run) or the blue **Garage pad**. Press
  **Park & Save** there, or **End Drive** anywhere to save progress.
- Keep an eye on coolant temperature, oil, fuel and battery in the gauge cluster.

## Repository layout

```
project.yml                         XcodeGen spec (app, MyFallCarCore framework, test bundles)
.github/workflows/build-ios-ipa.yml CI: tests + unsigned IPA + artifact
Package.swift                       SwiftPM manifest for the pure-Swift core and tests
MyFallCar/
  Data/            models.swift + parts_catalog.json, daily_beater.json, project_car.json, jobs.json
  Support/         PhysicsMath.swift (Vec2/Vec3, clamp, lerp, seeded RNG, Hermite), FrameworkBundle.swift
  CorePhysics/     PhysicsConstants, EngineSim, TransmissionSim, SuspensionRig, TireModel, VehicleRig
  GarageSystem/    AssemblyManager, EngineStartValidator, InventoryAndTrunk, VehicleBuild
  Gameplay/        DrivingSession, JobSystem, ShopService
  Track/           TrackLayout (circuit, terrain, grip, zones, LapTracker)
  Persistence/     SaveManager (JSON save, default save, 30 s auto-save interval)
  App/             MyFallCarApp.swift (@main), GameState.swift (ObservableObject app state)
  UI/              RootView.swift, GarageOverlayView.swift, ShopView.swift, HUDView.swift
  Rendering/       ProceduralCar.swift, GarageSceneController.swift, DrivingSceneController.swift
  InputAndFeedback/TouchOrbitControls.swift, DrivingControls.swift, RatchetHaptics.swift, EngineAudioEngine.swift
  Tests/           PhysicsTests.swift, AssemblyTests.swift
```

## Notes

- The two cars come from data files: the Daily Beater is complete, torqued and full of fluids; the
  Project Car is on jack stands with nothing installed, zero fluids, and its parts split between the
  garage shelves and the beater trunk.
- Core code uses no force unwraps on optional data and no force `try`; data loading errors show a
  readable message screen instead of crashing.
- The IPA is unsigned and meant only for personal sideloading with KSign.
