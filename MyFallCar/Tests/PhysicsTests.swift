import XCTest
import Foundation

#if canImport(MyFallCarCore)
@testable import MyFallCarCore
#else
@testable import MyFallCar
#endif

final class PhysicsTests: XCTestCase {
    static func loadData() throws -> GameData {
        let dataDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Data")
        return try GameData.load(fromDirectory: dataDir)
    }

    private func beaterFile(_ data: GameData) throws -> CarFile {
        return try XCTUnwrap(data.cars[.dailyBeater])
    }

    private func makeBeaterAssembly(_ file: CarFile) -> CarAssembly {
        return CarAssembly(carID: .dailyBeater, installed: file.initial.installedParts, fluids: file.initial.fluids)
    }

    private func makeBeaterRig(data: GameData, assembly: CarAssembly? = nil, surfaceMu: Double = 1.0, terrain: ((Double, Double) -> Double)? = nil) throws -> VehicleRig {
        let file = try beaterFile(data)
        let build = VehicleBuild(profile: file.profile, assembly: assembly ?? makeBeaterAssembly(file), catalog: data.catalog)
        return VehicleRig(
            config: build.config,
            condition: build.condition,
            startPosition: Vec2(0, 0),
            startHeading: 0,
            terrain: terrain ?? { _, _ in 0.0 },
            surface: { _, _ in surfaceMu }
        )
    }

    @discardableResult
    private func crank(_ rig: VehicleRig, clutch: Double = 1.0, maxSeconds: Double = 3.0) -> Bool {
        let steps = Int(maxSeconds / PhysicsConstants.fixedTimeStep)
        for _ in 0..<steps {
            rig.stepFixed(inputs: VehicleInputs(throttle: 0.0, clutch: clutch, ignitionOn: true, starterEngaged: true))
            if rig.engine.running { return true }
        }
        return false
    }

    private func hold(_ rig: VehicleRig, seconds: Double, inputs: VehicleInputs) {
        let steps = Int(seconds / PhysicsConstants.fixedTimeStep)
        for _ in 0..<steps {
            rig.stepFixed(inputs: inputs)
        }
    }

    /// Presses the clutch, selects first gear (waiting out the shift), then releases the
    /// clutch over `releaseSeconds` while holding `throttle`.
    private func launch(_ rig: VehicleRig, gear: Int = 1, throttle: Double = 0.6, releaseSeconds: Double = 1.6, totalSeconds: Double = 4.0) {
        rig.shiftToNeutral()
        hold(rig, seconds: 0.30, inputs: VehicleInputs(throttle: 0, clutch: 1, ignitionOn: true))
        if gear == 1 {
            rig.shiftUp()
        } else {
            rig.shiftDown()
        }
        hold(rig, seconds: 0.30, inputs: VehicleInputs(throttle: 0, clutch: 1, ignitionOn: true))
        let totalSteps = Int(totalSeconds / PhysicsConstants.fixedTimeStep)
        let releaseSteps = max(1, Int(releaseSeconds / PhysicsConstants.fixedTimeStep))
        for step in 0..<totalSteps {
            let clutch = step < releaseSteps ? 1.0 - Double(step) / Double(releaseSteps) : 0.0
            rig.stepFixed(inputs: VehicleInputs(throttle: throttle, clutch: clutch, ignitionOn: true))
        }
    }

    // MARK: Data and curves

    func testDataFilesLoadAndMatchBrief() throws {
        let data = try PhysicsTests.loadData()
        XCTAssertTrue(data.catalog.isLoaded)
        XCTAssertEqual(data.catalog.all.count, 33)
        XCTAssertGreaterThanOrEqual(data.jobs.count, 3)

        let beater = try beaterFile(data)
        XCTAssertEqual(beater.profile.drivetrain, .fwd)
        XCTAssertEqual(beater.profile.gearRatios.count, 4)
        XCTAssertEqual(beater.profile.massKg, 950, accuracy: 0.001)
        XCTAssertEqual(beater.profile.peakPowerHP, 75.0, accuracy: 6.0)
        XCTAssertEqual(beater.initial.installedParts.count, 29)
        XCTAssertEqual(beater.initial.fluids.fuelLiters, 40.0, accuracy: 0.001)
        XCTAssertEqual(beater.initial.fluids.oilLiters, 4.0, accuracy: 0.001)

        let project = try XCTUnwrap(data.cars[.projectCar])
        XCTAssertEqual(project.profile.drivetrain, .rwd)
        XCTAssertEqual(project.profile.gearRatios.count, 5)
        XCTAssertEqual(project.profile.massKg, 1180, accuracy: 0.001)
        XCTAssertEqual(project.profile.peakPowerHP, 220.0, accuracy: 14.0)
        XCTAssertTrue(project.initial.installedParts.isEmpty)
        XCTAssertEqual(project.initial.fluids.oilLiters, 0.0, accuracy: 0.001)
        XCTAssertEqual(project.initial.fluids.coolantLiters, 0.0, accuracy: 0.001)
        XCTAssertEqual(project.initial.fluids.fuelLiters, 0.0, accuracy: 0.001)
        XCTAssertFalse(project.initial.shelfParts.isEmpty)
        XCTAssertFalse(project.initial.trunkParts.isEmpty)

        // Every PartID in the catalog has a definition, at least one bolt and a valid tool.
        for id in PartID.allCases {
            let definition = data.catalog.definition(for: id)
            XCTAssertEqual(definition.id, id)
            XCTAssertFalse(definition.bolts.isEmpty, "\(id) has no bolts")
            XCTAssertTrue(ToolSize.allCases.contains(where: { $0 == definition.bolts[0].tool }))
            for dependency in definition.dependencies {
                XCTAssertNotNil(data.catalog.definitions[dependency])
            }
        }
    }

    func testTorqueCurveInterpolation() throws {
        let data = try PhysicsTests.loadData()
        let curve = TorqueCurve(points: try beaterFile(data).profile.torqueCurve)
        XCTAssertEqual(curve.torque(at: 800), 85, accuracy: 0.001)
        XCTAssertEqual(curve.torque(at: 4200), 114, accuracy: 0.001)
        XCTAssertEqual(curve.torque(at: 6000), 82, accuracy: 0.001)
        // Smooth interpolation between points.
        let mid = curve.torque(at: 2500)
        XCTAssertGreaterThan(mid, 100)
        XCTAssertLessThan(mid, 106)
        // Clamps outside the range.
        XCTAssertEqual(curve.torque(at: 100), 85, accuracy: 0.001)
        XCTAssertEqual(curve.torque(at: 9000), 82, accuracy: 0.001)
    }

    // MARK: Engine

    func testEngineCatchesAndIdles() throws {
        let data = try PhysicsTests.loadData()
        let rig = try makeBeaterRig(data: data)
        XCTAssertFalse(rig.engine.running)
        XCTAssertTrue(crank(rig), "Starter should catch the engine")
        hold(rig, seconds: 2.0, inputs: VehicleInputs(throttle: 0, clutch: 1, ignitionOn: true))
        XCTAssertTrue(rig.engine.running)
        XCTAssertEqual(rig.engine.rpm, 850, accuracy: 120)
        XCTAssertEqual(rig.transmission.gear, 0)
        XCTAssertFalse(rig.telemetry.starterCranking)
        XCTAssertGreaterThan(rig.telemetry.batteryVolts, 12.0)
    }

    func testEngineCannotCrankWithDeadBattery() throws {
        let data = try PhysicsTests.loadData()
        let file = try beaterFile(data)
        var assembly = makeBeaterAssembly(file)
        assembly.fluids.batteryCharge = 0.02
        let rig = try makeBeaterRig(data: data, assembly: assembly)
        XCTAssertFalse(crank(rig, maxSeconds: 2.0))
        XCTAssertFalse(rig.engine.running)
        XCTAssertLessThan(rig.engine.rpm, 20)
    }

    func testEngineStallsWhenClutchDumped() throws {
        let data = try PhysicsTests.loadData()
        let rig = try makeBeaterRig(data: data)
        XCTAssertTrue(crank(rig))
        hold(rig, seconds: 0.5, inputs: VehicleInputs(throttle: 0, clutch: 1, ignitionOn: true))
        rig.shiftUp() // N -> 1
        hold(rig, seconds: 0.3, inputs: VehicleInputs(throttle: 0, clutch: 1, ignitionOn: true))
        XCTAssertEqual(rig.transmission.gear, 1)
        // Dump the clutch with no throttle: engine speed falls below the stall threshold.
        var sawStall = false
        for _ in 0..<Int(0.6 / PhysicsConstants.fixedTimeStep) {
            rig.stepFixed(inputs: VehicleInputs(throttle: 0, clutch: 0, ignitionOn: true))
            if rig.telemetry.stalled { sawStall = true }
        }
        XCTAssertTrue(sawStall)
        XCTAssertFalse(rig.engine.running)
        XCTAssertLessThan(rig.engine.rpm, 420)
        XCTAssertLessThan(abs(rig.telemetry.speedMps), 0.5)
    }

    func testClutchLaunchAndGearShift() throws {
        let data = try PhysicsTests.loadData()
        let rig = try makeBeaterRig(data: data)
        XCTAssertTrue(crank(rig))
        hold(rig, seconds: 0.4, inputs: VehicleInputs(throttle: 0, clutch: 1, ignitionOn: true))
        launch(rig, gear: 1, throttle: 0.65, releaseSeconds: 1.8, totalSeconds: 4.0)
        XCTAssertTrue(rig.engine.running, "Engine must survive a smooth launch")
        XCTAssertGreaterThan(rig.telemetry.speedMps, 4.0, "Car should be moving after launching in 1st")
        XCTAssertEqual(rig.transmission.gear, 1)
        XCTAssertGreaterThan(rig.engine.rpm, 900)

        // Upshift to 2nd with the clutch pressed and keep accelerating.
        let speedBefore = rig.telemetry.speedMps
        rig.shiftUp()
        XCTAssertEqual(rig.transmission.gear, 2)
        hold(rig, seconds: 0.4, inputs: VehicleInputs(throttle: 0, clutch: 1, ignitionOn: true))
        hold(rig, seconds: 2.0, inputs: VehicleInputs(throttle: 0.7, clutch: 0, ignitionOn: true))
        XCTAssertGreaterThan(rig.telemetry.speedMps, speedBefore)
        XCTAssertTrue(rig.engine.running)
    }

    func testRevLimiterBounces() throws {
        let data = try PhysicsTests.loadData()
        let rig = try makeBeaterRig(data: data)
        XCTAssertTrue(crank(rig))
        hold(rig, seconds: 0.3, inputs: VehicleInputs(throttle: 0, clutch: 1, ignitionOn: true))
        var maxRPM = 0.0
        var sawLimiter = false
        var sawCut = false
        let steps = Int(6.0 / PhysicsConstants.fixedTimeStep)
        for _ in 0..<steps {
            rig.stepFixed(inputs: VehicleInputs(throttle: 1.0, clutch: 1.0, ignitionOn: true))
            maxRPM = max(maxRPM, rig.engine.rpm)
            if rig.telemetry.limiterActive { sawLimiter = true }
            if rig.engine.lastOutput.limiterCutting { sawCut = true }
        }
        XCTAssertTrue(sawLimiter)
        XCTAssertTrue(sawCut, "Hard limiter should cut fuel and bounce")
        XCTAssertGreaterThan(maxRPM, rig.config.engineConfig.softLimiterRPM - 100)
        XCTAssertLessThan(maxRPM, rig.config.engineConfig.hardLimiterRPM + 350)
        XCTAssertTrue(rig.engine.running)
    }

    func testAlternatorChargesBatteryAndBeltFailureStopsIt() throws {
        let data = try PhysicsTests.loadData()
        let file = try beaterFile(data)
        var condition = VehicleBuild(profile: file.profile, assembly: makeBeaterAssembly(file), catalog: data.catalog).condition
        condition.batteryCharge = 0.5
        let engine = EngineSim(config: VehicleConfig(profile: file.profile).engineConfig)
        var inputs = EngineInputs(throttle: 0.0, ignitionOn: true, starterEngaged: true)
        var output = engine.step(dt: PhysicsConstants.fixedTimeStep, inputs: inputs, condition: condition)
        var guardCount = 0
        while !engine.running && guardCount < 500 {
            condition.batteryCharge = output.batteryCharge
            output = engine.step(dt: PhysicsConstants.fixedTimeStep, inputs: inputs, condition: condition)
            guardCount += 1
        }
        XCTAssertTrue(engine.running)

        // Hold 2500 rpm via a locked driveline; the alternator must charge the battery.
        inputs = EngineInputs(throttle: 0.25, ignitionOn: true, starterEngaged: false)
        for _ in 0..<Int(4.0 / PhysicsConstants.fixedTimeStep) {
            output = engine.step(dt: PhysicsConstants.fixedTimeStep, inputs: inputs, condition: condition, lockRPM: 2500)
            condition.batteryCharge = output.batteryCharge
        }
        XCTAssertGreaterThan(output.alternatorAmps, 30)
        XCTAssertGreaterThan(condition.batteryCharge, 0.5)
        let chargedLevel = condition.batteryCharge

        // Missing serpentine belt: no charging, battery drains.
        condition.hasSerpentineBelt = false
        for _ in 0..<Int(4.0 / PhysicsConstants.fixedTimeStep) {
            output = engine.step(dt: PhysicsConstants.fixedTimeStep, inputs: inputs, condition: condition, lockRPM: 2500)
            condition.batteryCharge = output.batteryCharge
        }
        XCTAssertEqual(output.alternatorAmps, 0, accuracy: 0.001)
        XCTAssertLessThan(condition.batteryCharge, chargedLevel)
    }

    func testOverheatingTiedToRadiatorAndCoolant() throws {
        let data = try PhysicsTests.loadData()
        let file = try beaterFile(data)
        let baseCondition = VehicleBuild(profile: file.profile, assembly: makeBeaterAssembly(file), catalog: data.catalog).condition
        let config = VehicleConfig(profile: file.profile).engineConfig

        func run(condition: EngineCondition, seconds: Double) -> EngineSim {
            let engine = EngineSim(config: config)
            engine.syncRPM(2500)
            var cond = condition
            var inputs = EngineInputs(throttle: 0.0, ignitionOn: true, starterEngaged: false)
            var output = engine.step(dt: PhysicsConstants.fixedTimeStep, inputs: inputs, condition: cond, lockRPM: 2500)
            // Crank until running.
            inputs = EngineInputs(throttle: 0.0, ignitionOn: true, starterEngaged: true)
            var guardCount = 0
            while !engine.running && guardCount < 600 {
                cond.batteryCharge = output.batteryCharge
                output = engine.step(dt: PhysicsConstants.fixedTimeStep, inputs: inputs, condition: cond)
                guardCount += 1
            }
            inputs = EngineInputs(throttle: 1.0, ignitionOn: true, starterEngaged: false)
            cond.airflow = 1.0
            for _ in 0..<Int(seconds / PhysicsConstants.fixedTimeStep) {
                output = engine.step(dt: PhysicsConstants.fixedTimeStep, inputs: inputs, condition: cond, lockRPM: 5000)
                cond.batteryCharge = output.batteryCharge
            }
            return engine
        }

        var healthy = baseCondition
        healthy.batteryCharge = 1.0
        let healthyEngine = run(condition: healthy, seconds: 20.0)
        XCTAssertLessThan(healthyEngine.coolantTempC, healthyEngine.config.overheatWarningC)

        var noRadiator = healthy
        noRadiator.hasRadiator = false
        let hotEngine = run(condition: noRadiator, seconds: 25.0)
        XCTAssertGreaterThan(hotEngine.coolantTempC, healthyEngine.coolantTempC + 15)
        XCTAssertTrue(hotEngine.overheating || hotEngine.lastOutput.overheatWarning)

        var lowCoolant = healthy
        lowCoolant.coolantLiters = 0.4
        let lowEngine = run(condition: lowCoolant, seconds: 20.0)
        XCTAssertGreaterThan(lowEngine.coolantTempC, healthyEngine.coolantTempC + 5)
    }

    func testMisfireAndPowerLossFromLooseSparkPlugs() throws {
        let data = try PhysicsTests.loadData()
        let file = try beaterFile(data)
        let baseCondition = VehicleBuild(profile: file.profile, assembly: makeBeaterAssembly(file), catalog: data.catalog).condition
        let config = VehicleConfig(profile: file.profile).engineConfig

        func stepEngine(_ condition: inout EngineCondition, engine: EngineSim, steps: Int) -> (misfires: Int, powerLoss: Double) {
            engine.syncRPM(2000)
            var inputs = EngineInputs(throttle: 0.0, ignitionOn: true, starterEngaged: true)
            var output = engine.step(dt: PhysicsConstants.fixedTimeStep, inputs: inputs, condition: condition, lockRPM: 1200)
            var guardCount = 0
            while !engine.running && guardCount < 600 {
                condition.batteryCharge = output.batteryCharge
                output = engine.step(dt: PhysicsConstants.fixedTimeStep, inputs: inputs, condition: condition)
                guardCount += 1
            }
            inputs = EngineInputs(throttle: 0.6, ignitionOn: true, starterEngaged: false)
            var misfires = 0
            for _ in 0..<steps {
                output = engine.step(dt: PhysicsConstants.fixedTimeStep, inputs: inputs, condition: condition, lockRPM: 2000)
                condition.batteryCharge = output.batteryCharge
                misfires += output.misfireCount
            }
            return (misfires, output.powerLossFraction)
        }

        var tight = baseCondition
        tight.sparkPlugTightness = 1.0
        let tightEngine = EngineSim(config: config)
        let tightResult = stepEngine(&tight, engine: tightEngine, steps: 240)
        XCTAssertEqual(tightResult.misfires, 0)
        XCTAssertEqual(tightResult.powerLoss, 0.0, accuracy: 0.0001)

        var loose = baseCondition
        loose.sparkPlugTightness = 0.35
        let looseEngine = EngineSim(config: config)
        let looseResult = stepEngine(&loose, engine: looseEngine, steps: 240)
        XCTAssertGreaterThan(looseResult.powerLoss, 0.15)
        XCTAssertLessThan(looseResult.powerLoss, 0.9)
        XCTAssertGreaterThan(looseResult.misfires, 2)
    }

    // MARK: Suspension

    func testSuspensionStaticLoadsWeightTransferAndARB() throws {
        let data = try PhysicsTests.loadData()
        let file = try beaterFile(data)
        let profile = file.profile
        let config = SuspensionConfig.make(profile: profile)
        let rig = SuspensionRig(config: config)
        let weight = profile.massKg * PhysicsConstants.gravity

        let staticOut = rig.step(
            bodyHeight: config.staticRideHeight,
            pitch: config.staticPitch,
            roll: config.staticRoll,
            heaveRate: 0,
            pitchRate: 0,
            rollRate: 0,
            bodyPosition: Vec2(0, 0),
            heading: 0,
            downforce: [0, 0, 0, 0],
            terrain: { _, _ in 0.0 }
        )
        XCTAssertEqual(staticOut.normalLoads.count, 4)
        let total = staticOut.normalLoads.reduce(0, +)
        XCTAssertEqual(total, weight, accuracy: weight * 0.01)
        XCTAssertEqual(staticOut.normalLoads[0], staticOut.normalLoads[1], accuracy: 20)
        XCTAssertGreaterThan(staticOut.normalLoads[0], staticOut.normalLoads[2], "FWD beater is nose heavy")
        XCTAssertEqual(staticOut.normalLoads[0] + staticOut.normalLoads[1], weight * profile.frontWeightDistribution, accuracy: weight * 0.01)

        // Nose up pitch unloads the front and loads the rear (braking squat, acceleration lift).
        let pitched = rig.step(
            bodyHeight: config.staticRideHeight,
            pitch: config.staticPitch + 0.04,
            roll: config.staticRoll,
            heaveRate: 0,
            pitchRate: 0,
            rollRate: 0,
            bodyPosition: Vec2(0, 0),
            heading: 0,
            downforce: [0, 0, 0, 0],
            terrain: { _, _ in 0.0 }
        )
        XCTAssertLessThan(pitched.normalLoads[0], staticOut.normalLoads[0])
        XCTAssertGreaterThan(pitched.normalLoads[2], staticOut.normalLoads[2])

        // Roll transfers load across the axle and the ARB resists it.
        let rolled = rig.step(
            bodyHeight: config.staticRideHeight,
            pitch: config.staticPitch,
            roll: config.staticRoll + 0.03,
            heaveRate: 0,
            pitchRate: 0,
            rollRate: 0,
            bodyPosition: Vec2(0, 0),
            heading: 0,
            downforce: [0, 0, 0, 0],
            terrain: { _, _ in 0.0 }
        )
        XCTAssertLessThan(rolled.normalLoads[0], rolled.normalLoads[1], "Left side up unloads the left tire")
        XCTAssertLessThan(rolled.corners[0].arbForce, 0)
        XCTAssertGreaterThan(rolled.corners[1].arbForce, 0)

        // Downforce adds normal load without changing static spring force.
        let fast = rig.step(
            bodyHeight: config.staticRideHeight,
            pitch: config.staticPitch,
            roll: config.staticRoll,
            heaveRate: 0,
            pitchRate: 0,
            rollRate: 0,
            bodyPosition: Vec2(0, 0),
            heading: 0,
            downforce: [300, 300, 400, 400],
            terrain: { _, _ in 0.0 }
        )
        XCTAssertEqual(fast.normalLoads.reduce(0, +), weight + 1400, accuracy: weight * 0.02)
        XCTAssertEqual(fast.downforceTotal, 1400, accuracy: 1)

        // Bump stop force grows when compression passes max travel.
        let kerb = rig.step(
            bodyHeight: config.staticRideHeight + 0.35,
            pitch: config.staticPitch,
            roll: config.staticRoll,
            heaveRate: 0,
            pitchRate: 0,
            rollRate: 0,
            bodyPosition: Vec2(0, 0),
            heading: 0,
            downforce: [0, 0, 0, 0],
            terrain: { _, _ in 0.0 }
        )
        XCTAssertTrue(kerb.corners.contains(where: { $0.airborne }))
        XCTAssertTrue(kerb.anyAirborne)
    }

    func testLooseSuspensionBoltCausesAlignmentPull() throws {
        let data = try PhysicsTests.loadData()
        let profile = try beaterFile(data).profile
        let tightConfig = SuspensionConfig.make(profile: profile)
        let tightOut = SuspensionRig(config: tightConfig).step(
            bodyHeight: tightConfig.staticRideHeight,
            pitch: tightConfig.staticPitch,
            roll: tightConfig.staticRoll,
            heaveRate: 0, pitchRate: 0, rollRate: 0,
            bodyPosition: Vec2(0, 0), heading: 0, downforce: [0, 0, 0, 0], terrain: { _, _ in 0.0 }
        )
        XCTAssertEqual(tightOut.alignmentSteerBias, 0, accuracy: 1e-6)

        let looseConfig = SuspensionConfig.make(profile: profile, cornerTightness: [0.15, 1.0, 1.0, 1.0])
        let looseOut = SuspensionRig(config: looseConfig).step(
            bodyHeight: looseConfig.staticRideHeight,
            pitch: looseConfig.staticPitch,
            roll: looseConfig.staticRoll,
            heaveRate: 0, pitchRate: 0, rollRate: 0,
            bodyPosition: Vec2(0, 0), heading: 0, downforce: [0, 0, 0, 0], terrain: { _, _ in 0.0 }
        )
        XCTAssertGreaterThan(looseOut.alignmentSteerBias, 0.01, "Loose front-left bolt must pull the steering left")
        XCTAssertGreaterThan(looseOut.corners[0].alignmentToe, 0)
    }

    // MARK: Tires

    func testPacejkaGripCurveLoadScalingAndFrictionCircle() {
        let config = TireConfig(nominalMu: 1.0, rollingResistance: 0.014, nominalLoadN: 3500)
        let load = 3500.0
        let mu = TireModel.effectiveMu(config: config, normalLoad: load, surfaceMu: 1.0)
        XCTAssertEqual(mu, 1.0, accuracy: 0.0001)

        // Lateral force peaks near the peak slip angle then falls away (grip vs. drift).
        let peakAngle = config.peakSlipAngle
        let atPeak = abs(TireModel.lateralForce(slipAngle: peakAngle, normalLoad: load, mu: mu, config: config))
        let atSlide = abs(TireModel.lateralForce(slipAngle: 0.8, normalLoad: load, mu: mu, config: config))
        XCTAssertGreaterThan(atPeak, load * 0.95)
        XCTAssertLessThan(atSlide, atPeak * 0.95)
        XCTAssertGreaterThan(atSlide, atPeak * 0.75)
        XCTAssertLessThan(TireModel.lateralForce(slipAngle: 0.1, normalLoad: load, mu: mu, config: config), 0, "Sliding left is pushed right")
        XCTAssertEqual(TireModel.lateralForce(slipAngle: 0, normalLoad: load, mu: mu, config: config), 0, accuracy: 1e-9)

        // Longitudinal force peaks around the peak slip ratio and scales with load.
        let atPeakLong = TireModel.longitudinalForce(slipRatio: config.peakSlipRatio, normalLoad: load, mu: mu, config: config)
        let atSlideLong = TireModel.longitudinalForce(slipRatio: 1.0, normalLoad: load, mu: mu, config: config)
        XCTAssertGreaterThan(atPeakLong, load * 0.95)
        XCTAssertLessThan(atSlideLong, atPeakLong)
        let muDouble = TireModel.effectiveMu(config: config, normalLoad: load * 2, surfaceMu: 1.0)
        XCTAssertLessThan(muDouble, mu, "Grip drops slightly at higher load")
        let atDoubleLoad = TireModel.longitudinalForce(slipRatio: config.peakSlipRatio, normalLoad: load * 2, mu: muDouble, config: config)
        XCTAssertGreaterThan(atDoubleLoad, atPeakLong * 1.7)
        XCTAssertLessThan(atDoubleLoad, atPeakLong * 2.0)

        // Low normal load (unloaded inside wheel) produces much less grip.
        let light = TireModel.longitudinalForce(slipRatio: config.peakSlipRatio, normalLoad: load * 0.25, mu: mu, config: config)
        XCTAssertLessThan(light, atPeakLong * 0.3)

        // Combined slip stays inside the friction circle.
        let forces = TireModel.combinedForces(slipRatio: 0.6, slipAngle: 0.5, normalLoad: load, mu: mu, config: config)
        let magnitude = sqrt(forces.fx * forces.fx + forces.fy * forces.fy)
        XCTAssertLessThanOrEqual(magnitude, load * mu + 0.5)

        // Surface grip scales the force.
        let wet = TireModel.effectiveMu(config: config, normalLoad: load, surfaceMu: 0.4)
        XCTAssertEqual(wet, 0.4, accuracy: 0.0001)
    }

    func testBrakeLockupAndWheelSpin() {
        let config = TireConfig(nominalMu: 1.0, rollingResistance: 0.014, nominalLoadN: 3500)
        let dt = PhysicsConstants.fixedTimeStep
        // Locked wheel: 20 m/s forward, zero wheel speed, big brake torque.
        let lockedInput = TireInput(wheelOmega: 0, wheelRadius: 0.31, vx: 20, vy: 0, normalLoad: 3500, surfaceMu: 1.0, driveTorque: 0, brakeTorque: 3000, parkingBrake: false, wheelInertia: 1.2, dt: dt, peakSlipRatio: config.peakSlipRatio, peakSlipAngle: config.peakSlipAngle)
        let locked = TireModel.stepWheel(input: lockedInput, config: config, surfaceMu: 1.0)
        XCTAssertTrue(locked.locked)
        XCTAssertLessThan(locked.slipRatio, -0.9)
        XCTAssertLessThan(locked.forceLongitudinal, 0, "Locked tire drags against motion")

        // Wheelspin: huge drive torque on a light load spins the tire up.
        var omega = 0.0
        var spinOut = TireOutput()
        for _ in 0..<60 {
            let input = TireInput(wheelOmega: omega, wheelRadius: 0.31, vx: 0.0, vy: 0, normalLoad: 2500, surfaceMu: 0.5, driveTorque: 1500, brakeTorque: 0, parkingBrake: false, wheelInertia: 1.2, dt: dt, peakSlipRatio: config.peakSlipRatio, peakSlipAngle: config.peakSlipAngle)
            spinOut = TireModel.stepWheel(input: input, config: config, surfaceMu: 0.5)
            omega = spinOut.wheelOmega
        }
        XCTAssertGreaterThan(spinOut.slipRatio, config.peakSlipRatio * 1.5)
        XCTAssertTrue(spinOut.spinning)
        XCTAssertGreaterThan(spinOut.squeal, 0.2)
        XCTAssertGreaterThan(spinOut.forceLongitudinal, 0)
        XCTAssertLessThan(spinOut.forceLongitudinal, 2500 * 0.5 + 1, "Spin cannot exceed the friction limit")
    }

    // MARK: Vehicle integration

    func testFixedStepAccumulatorAndTelemetry() throws {
        let data = try PhysicsTests.loadData()
        let rig = try makeBeaterRig(data: data)
        rig.update(dt: 0.04, inputs: VehicleInputs(throttle: 0, clutch: 1, ignitionOn: false))
        XCTAssertEqual(rig.totalSubsteps, 4, "0.04 s at 120 Hz should run 4 fixed steps")
        XCTAssertFalse(rig.telemetry.engineRunning)
        XCTAssertEqual(rig.telemetry.gearLabel, "N")
        XCTAssertEqual(rig.telemetry.wheelLoads.count, 4)
        XCTAssertEqual(rig.telemetry.slipAngles.count, 4)
        XCTAssertEqual(rig.telemetry.slipRatios.count, 4)
        let totalLoad = rig.telemetry.wheelLoads.reduce(0, +)
        XCTAssertEqual(totalLoad, 950 * PhysicsConstants.gravity, accuracy: 950 * PhysicsConstants.gravity * 0.02)
        XCTAssertGreaterThan(rig.telemetry.batteryVolts, 12.0)

        // Very large frame gaps are clamped instead of spiralling.
        rig.update(dt: 5.0, inputs: VehicleInputs())
        XCTAssertLessThanOrEqual(rig.totalSubsteps - 4, PhysicsConstants.maxStepsPerFrame)
    }

    func testFuelBurnAndOilLeakFromLooseBolts() throws {
        let data = try PhysicsTests.loadData()
        let file = try beaterFile(data)

        func run(seconds: Double, oilPanTightness: Double) throws -> VehicleRig {
            var assembly = makeBeaterAssembly(file)
            if let index = assembly.installed.firstIndex(where: { $0.partID == .oilPan }) {
                assembly.installed[index].tightness = assembly.installed[index].tightness.map { _ in oilPanTightness }
            }
            let rig = try makeBeaterRig(data: data, assembly: assembly)
            XCTAssertTrue(crank(rig))
            hold(rig, seconds: seconds, inputs: VehicleInputs(throttle: 0.5, clutch: 1, ignitionOn: true, starterEngaged: false))
            return rig
        }

        let tight = try run(seconds: 4.0, oilPanTightness: 1.0)
        let loose = try run(seconds: 4.0, oilPanTightness: 0.35)

        let initialFuel = file.initial.fluids.fuelLiters
        XCTAssertLessThan(tight.telemetry.fuelLiters, initialFuel - 0.005, "Running engine must burn fuel")
        XCTAssertLessThan(loose.telemetry.fuelLiters, initialFuel - 0.005)

        let initialOil = file.initial.fluids.oilLiters
        XCTAssertLessThan(tight.telemetry.oilLiters, initialOil, "A healthy engine uses a tiny amount of oil")
        XCTAssertLessThan(loose.telemetry.oilLiters, tight.telemetry.oilLiters - 0.01, "Loose oil pan bolts must leak oil")
        XCTAssertGreaterThan(loose.telemetry.oilLiters, 0.0)
    }

    func testReverseGearDrivesBackwards() throws {
        let data = try PhysicsTests.loadData()
        let rig = try makeBeaterRig(data: data)
        XCTAssertTrue(crank(rig))
        hold(rig, seconds: 0.4, inputs: VehicleInputs(throttle: 0, clutch: 1, ignitionOn: true))
        rig.shiftDown() // N -> R
        XCTAssertEqual(rig.transmission.gear, -1)
        XCTAssertEqual(rig.transmission.gearLabel, "R")
        hold(rig, seconds: 0.3, inputs: VehicleInputs(throttle: 0, clutch: 1, ignitionOn: true))
        XCTAssertEqual(rig.telemetry.gearLabel, "R")
        XCTAssertEqual(rig.telemetry.gear, -1)
        let totalSteps = Int(3.5 / PhysicsConstants.fixedTimeStep)
        let releaseSteps = Int(1.6 / PhysicsConstants.fixedTimeStep)
        for step in 0..<totalSteps {
            let clutch = step < releaseSteps ? 1.0 - Double(step) / Double(releaseSteps) : 0.0
            rig.stepFixed(inputs: VehicleInputs(throttle: 0.6, clutch: clutch, ignitionOn: true))
        }
        XCTAssertTrue(rig.engine.running)
        XCTAssertLessThan(rig.telemetry.speedMps, -0.5, "Reverse gear must move the car backwards")
        XCTAssertLessThan(rig.telemetry.position.x, 0)
    }

    func testBrakingSlowsTheCar() throws {
        let data = try PhysicsTests.loadData()
        let rig = try makeBeaterRig(data: data)
        XCTAssertTrue(crank(rig))
        hold(rig, seconds: 0.4, inputs: VehicleInputs(throttle: 0, clutch: 1, ignitionOn: true))
        launch(rig, gear: 1, throttle: 0.7, releaseSeconds: 1.8, totalSeconds: 4.0)
        let speedBefore = rig.telemetry.speedMps
        XCTAssertGreaterThan(speedBefore, 4.0)
        hold(rig, seconds: 1.2, inputs: VehicleInputs(throttle: 0, brake: 0.8, clutch: 1, ignitionOn: true))
        XCTAssertLessThan(rig.telemetry.speedMps, speedBefore - 2.0, "Brakes must slow the car")
    }

    func testWheelspinAndSquealOnLowGripSurface() throws {
        let data = try PhysicsTests.loadData()
        let rig = try makeBeaterRig(data: data, surfaceMu: 0.35)
        XCTAssertTrue(crank(rig))
        hold(rig, seconds: 0.4, inputs: VehicleInputs(throttle: 0, clutch: 1, ignitionOn: true))
        rig.shiftUp()
        hold(rig, seconds: 0.3, inputs: VehicleInputs(throttle: 0, clutch: 1, ignitionOn: true))
        let peakSlip = rig.config.tireConfig.peakSlipRatio
        var maxFrontSlip = 0.0
        var maxSqueal = 0.0
        let totalSteps = Int(1.5 / PhysicsConstants.fixedTimeStep)
        let releaseSteps = Int(0.45 / PhysicsConstants.fixedTimeStep)
        for step in 0..<totalSteps {
            let clutch = step < releaseSteps ? 1.0 - Double(step) / Double(releaseSteps) : 0.0
            rig.stepFixed(inputs: VehicleInputs(throttle: 1.0, clutch: clutch, ignitionOn: true))
            maxFrontSlip = max(maxFrontSlip, max(abs(rig.telemetry.slipRatios[0]), abs(rig.telemetry.slipRatios[1])))
            maxSqueal = max(maxSqueal, rig.telemetry.tireSqueal)
        }
        XCTAssertGreaterThan(maxFrontSlip, peakSlip * 1.3, "Low grip + full throttle should spin the front tires")
        XCTAssertGreaterThan(maxSqueal, 0.1)
        XCTAssertTrue(rig.engine.running)
        XCTAssertEqual(rig.telemetry.wheelLoads.count, 4)
        XCTAssertLessThan(rig.telemetry.surfaceMu, 0.5)
    }

    func testTelemetryReportsActiveFaults() throws {
        let data = try PhysicsTests.loadData()
        let file = try beaterFile(data)
        var assembly = makeBeaterAssembly(file)
        // Loose spark plugs + low oil + loose wheel lugs.
        if let index = assembly.installed.firstIndex(where: { $0.partID == .sparkPlugsSet }) {
            assembly.installed[index].tightness = assembly.installed[index].tightness.map { _ in 0.3 }
        }
        if let index = assembly.installed.firstIndex(where: { $0.partID == .suspensionFL }) {
            assembly.installed[index].tightness = assembly.installed[index].tightness.map { _ in 0.2 }
        }
        assembly.fluids.oilLiters = 0.4
        let rig = try makeBeaterRig(data: data, assembly: assembly)
        // A dead engine cannot crank with low oil? It still cranks; start it.
        XCTAssertTrue(crank(rig))
        var misfires = 0
        for _ in 0..<Int(1.5 / PhysicsConstants.fixedTimeStep) {
            rig.stepFixed(inputs: VehicleInputs(throttle: 0.5, clutch: 1, ignitionOn: true))
            misfires += rig.telemetry.misfireCount
        }
        XCTAssertTrue(rig.telemetry.activeFaults.contains("MISFIRE"))
        XCTAssertTrue(rig.telemetry.activeFaults.contains("LOW OIL PRESSURE"))
        XCTAssertTrue(rig.telemetry.activeFaults.contains("ALIGNMENT PULL"))
        XCTAssertGreaterThan(misfires, 0)
        XCTAssertGreaterThan(abs(rig.telemetry.alignmentPull), 0.004)
        XCTAssertGreaterThan(abs(rig.telemetry.bodyPitch) + rig.telemetry.wheelLoads.reduce(0, +), 0)

        // Terrain: hills raise the body but keep the car on the wheels.
        let hilly = try makeBeaterRig(data: data, terrain: { x, _ in x * 0.0 + 1.0 })
        hold(hilly, seconds: 0.5, inputs: VehicleInputs(throttle: 0, clutch: 1, ignitionOn: false))
        XCTAssertEqual(hilly.telemetry.bodyHeight, 1.0 + hilly.config.suspensionConfig.staticRideHeight, accuracy: 0.08)
        XCTAssertTrue(hilly.telemetry.coolantTempC >= PhysicsConstants.ambientTempC - 10)
    }

    // MARK: Track

    func testTrackLayoutTerrainSurfaceAndLapTracking() throws {
        let data = try PhysicsTests.loadData()
        let track = TrackLayout.standard
        XCTAssertGreaterThan(track.totalLength, 500)
        XCTAssertGreaterThan(track.samples.count, 60)
        XCTAssertEqual(track.terrainHeight(x: 0, y: 0), 0, accuracy: 0.001)
        XCTAssertGreaterThan(track.terrainHeight(x: 100, y: 135), 1.5, "Far side of the circuit has gentle hills")
        XCTAssertEqual(track.surfaceMu(x: 0, y: 0), 1.0, accuracy: 0.001)
        let offRoad = track.surfaceMu(x: 0, y: -80)
        XCTAssertLessThan(offRoad, 0.7, "Off-road grip is lower than asphalt")
        XCTAssertTrue(track.isInsideShopZone(track.shopZoneCenter))
        XCTAssertTrue(track.isInsideGarageZone(track.garageZoneCenter))
        XCTAssertFalse(track.isInsideShopZone(track.startPosition))

        // Walk a point around the circuit centreline and confirm one lap is detected.
        var tracker = LapTracker()
        let start = track.startPosition
        tracker.reset(at: start, track: track)
        var laps = 0
        let count = track.samples.count
        for step in 1...count + 2 {
            let sample = track.samples[step % count]
            if tracker.update(position: sample.position, track: track) { laps += 1 }
        }
        XCTAssertEqual(laps, 1)

        // A driving session with the beater starts on the road and updates job progress.
        let file = try beaterFile(data)
        let assembly = CarAssembly(carID: .dailyBeater, installed: file.initial.installedParts, fluids: file.initial.fluids)
        let build = VehicleBuild(profile: file.profile, assembly: assembly, catalog: data.catalog)
        let jobs = JobSystem(jobs: data.jobs)
        let session = DrivingSession(carID: .dailyBeater, profile: file.profile, build: build, track: track, jobs: jobs)
        var result = session.update(dt: 0.02, inputs: VehicleInputs(throttle: 0, clutch: 1, ignitionOn: true, starterEngaged: true))
        for _ in 0..<100 {
            result = session.update(dt: 0.02, inputs: VehicleInputs(throttle: 0, clutch: 1, ignitionOn: true, starterEngaged: true))
        }
        XCTAssertTrue(result.telemetry.engineRunning)
        XCTAssertFalse(result.isAtShop)
        XCTAssertNotNil(result.activeJob)
        XCTAssertGreaterThan(result.jobTarget, 0)
        XCTAssertEqual(result.telemetry.gear, 0)
    }
}
