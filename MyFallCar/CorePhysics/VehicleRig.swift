import Foundation

// MARK: - Vehicle configuration

public struct VehicleConfig: Sendable {
    public var profile: CarProfile
    public var engineConfig: EngineConfig
    public var transmissionConfig: TransmissionConfig
    public var suspensionConfig: SuspensionConfig
    public var tireConfig: TireConfig
    public var yawInertia: Double
    public var pitchInertia: Double
    public var rollInertia: Double
    public var downforceFrontShare: Double
    public var fuelConsumptionFactor: Double

    public init(profile: CarProfile, cornerTightness: [Double] = [1.0, 1.0, 1.0, 1.0], batteryCapacityAh: Double? = nil) {
        self.profile = profile

        var engine = EngineConfig(torqueCurve: TorqueCurve(points: profile.torqueCurve))
        engine.idleRPM = profile.idleRPM
        engine.stallRPM = profile.stallRPM
        engine.startCatchRPM = profile.stallRPM * 1.15
        engine.softLimiterRPM = profile.softLimiterRPM
        engine.hardLimiterRPM = profile.hardLimiterRPM
        engine.flywheelInertia = profile.flywheelInertia
        engine.starterTorque = profile.starterTorque
        engine.displacementL = profile.displacementL
        engine.cylinders = profile.cylinders
        engine.alternatorMaxAmps = profile.alternatorMaxAmps
        engine.alternatorCutInRPM = profile.alternatorCutInRPM
        engine.batteryCapacityAh = batteryCapacityAh ?? profile.batteryCapacityAh
        self.engineConfig = engine

        self.transmissionConfig = TransmissionConfig(
            gearRatios: profile.gearRatios,
            reverseGearRatio: profile.reverseGearRatio,
            finalDrive: profile.finalDrive,
            drivetrainEfficiency: profile.drivetrainEfficiency,
            drivetrain: profile.drivetrain,
            clutchCapacityNm: profile.clutchCapacityNm,
            awdFrontBias: profile.awdFrontBias
        )
        self.suspensionConfig = SuspensionConfig.make(profile: profile, cornerTightness: cornerTightness)
        self.tireConfig = TireConfig(nominalMu: profile.tireGrip, rollingResistance: profile.rollingResistance, nominalLoadN: max(profile.massKg * PhysicsConstants.gravity / 4.0, 1.0))
        self.yawInertia = profile.massKg * 1.45
        self.pitchInertia = profile.massKg * 2.4
        self.rollInertia = profile.massKg * 0.75
        self.downforceFrontShare = 0.45
        self.fuelConsumptionFactor = 9.5e-7
    }
}

// MARK: - Inputs

public struct VehicleInputs: Equatable, Sendable {
    public var throttle: Double
    public var brake: Double
    /// Clutch pedal: 0 = up (engaged), 1 = pressed to the floor (disengaged).
    public var clutch: Double
    /// Steering: -1 = full right, +1 = full left.
    public var steer: Double
    public var ignitionOn: Bool
    public var starterEngaged: Bool
    public var parkingBrake: Bool

    public init(throttle: Double = 0.0, brake: Double = 0.0, clutch: Double = 0.0, steer: Double = 0.0, ignitionOn: Bool = false, starterEngaged: Bool = false, parkingBrake: Bool = false) {
        self.throttle = clamp01(throttle)
        self.brake = clamp01(brake)
        self.clutch = clamp01(clutch)
        self.steer = clamp(steer, -1.0, 1.0)
        self.ignitionOn = ignitionOn
        self.starterEngaged = starterEngaged
        self.parkingBrake = parkingBrake
    }
}

// MARK: - Telemetry

public struct Telemetry: Equatable, Sendable {
    public var time: Double = 0.0
    public var position: Vec2 = Vec2(0, 0)
    public var heading: Double = 0.0
    public var velocityWorld: Vec2 = Vec2(0, 0)
    public var speedKmh: Double = 0.0
    /// Signed forward speed in m/s (+ forward, - reverse).
    public var speedMps: Double = 0.0
    public var rpm: Double = 0.0
    public var gear: Int = 0
    public var gearLabel: String = "N"
    public var engineRunning: Bool = false
    public var stalled: Bool = false
    public var starterCranking: Bool = false
    public var limiterActive: Bool = false
    public var clutchLocked: Bool = false
    public var clutchSlipRPM: Double = 0.0
    public var shifting: Bool = false
    public var throttle: Double = 0.0
    public var brake: Double = 0.0
    public var clutch: Double = 0.0
    public var steerInput: Double = 0.0
    public var steerAngle: Double = 0.0
    public var boostBar: Double = 0.0
    public var wheelLoads: [Double] = [0, 0, 0, 0]
    public var slipAngles: [Double] = [0, 0, 0, 0]
    public var slipRatios: [Double] = [0, 0, 0, 0]
    public var wheelOmegas: [Double] = [0, 0, 0, 0]
    public var wheelCompressions: [Double] = [0, 0, 0, 0]
    public var wheelAirborne: [Bool] = [false, false, false, false]
    public var wheelSteerAngles: [Double] = [0, 0, 0, 0]
    public var wheelSpinAngles: [Double] = [0, 0, 0, 0]
    public var wheelSqueal: [Double] = [0, 0, 0, 0]
    public var tireSqueal: Double = 0.0
    public var normalLoadTotal: Double = 0.0
    public var oilTempC: Double = PhysicsConstants.ambientTempC
    public var coolantTempC: Double = PhysicsConstants.ambientTempC
    public var batteryVolts: Double = 12.6
    public var batteryCharge: Double = 1.0
    public var alternatorAmps: Double = 0.0
    public var fuelLiters: Double = 0.0
    public var oilLiters: Double = 0.0
    public var coolantLiters: Double = 0.0
    public var fuelCapacityL: Double = 0.0
    public var oilCapacityL: Double = 0.0
    public var coolantCapacityL: Double = 0.0
    /// World height of the body centre of gravity.
    public var bodyHeight: Double = 0.6
    /// Heave offset relative to static ride height (+ = body pushed up).
    public var heave: Double = 0.0
    /// Body pitch, + = nose up.
    public var bodyPitch: Double = 0.0
    /// Body roll, + = left side up.
    public var bodyRoll: Double = 0.0
    public var lateralG: Double = 0.0
    public var longitudinalG: Double = 0.0
    public var yawRate: Double = 0.0
    public var activeFaults: [String] = []
    public var misfireCount: Int = 0
    public var misfirePulse: Bool = false
    public var powerLossFraction: Double = 0.0
    public var alignmentPull: Double = 0.0
    public var surfaceMu: Double = 1.0
    public var odometerM: Double = 0.0
    public var anyWheelAirborne: Bool = false
    public var overheatWarning: Bool = false
    public var overheating: Bool = false
    public var oilPressureOk: Bool = true
    public var fuelCut: Bool = false
    public var engineSeized: Bool = false
    public var wheelWorldPositions: [Vec2] = []
    public var suspensionStaticRideHeight: Double = 0.6
    public var suspensionRestLength: Double = 0.34
}

// MARK: - Vehicle state

public struct VehicleState: Equatable, Sendable {
    public var position: Vec2
    public var heading: Double
    public var vx: Double
    public var vy: Double
    public var yawRate: Double
    public var bodyHeight: Double
    public var heaveRate: Double
    public var pitch: Double
    public var pitchRate: Double
    public var roll: Double
    public var rollRate: Double
    public var wheelOmegas: [Double]
    public var wheelSpinAngles: [Double]
    public var wheelSteerAngles: [Double]
    public var odometer: Double

    public init(position: Vec2, heading: Double, bodyHeight: Double) {
        self.position = position
        self.heading = heading
        self.vx = 0.0
        self.vy = 0.0
        self.yawRate = 0.0
        self.bodyHeight = bodyHeight
        self.heaveRate = 0.0
        self.pitch = 0.0
        self.pitchRate = 0.0
        self.roll = 0.0
        self.rollRate = 0.0
        self.wheelOmegas = [0, 0, 0, 0]
        self.wheelSpinAngles = [0, 0, 0, 0]
        self.wheelSteerAngles = [0, 0, 0, 0]
        self.odometer = 0.0
    }
}

// MARK: - Vehicle rig

/// Full vehicle simulation. Steps at a fixed 120 Hz accumulator and exposes `Telemetry`.
/// Pure Swift: no UIKit, SceneKit or Metal, so it can be tested headlessly.
public final class VehicleRig {
    public let config: VehicleConfig
    public let engine: EngineSim
    public let transmission: TransmissionSim
    public let suspension: SuspensionRig

    public var condition: EngineCondition
    public private(set) var state: VehicleState
    public private(set) var telemetry: Telemetry = Telemetry()

    /// Ground height sampler in world coordinates (x, y). Defaults to a flat plane.
    public var terrain: (Double, Double) -> Double
    /// Surface grip multiplier sampler (1.0 = asphalt). Defaults to dry asphalt.
    public var surface: (Double, Double) -> Double
    /// Max steering angle at the front wheels (radians) at low speed.
    public var maxSteerAngle: Double = 0.52
    public var maxSteerRate: Double = 3.2

    private var accumulator: Double = 0.0
    private var lastSuspension = SuspensionOutput()
    private var lastTires: [TireOutput] = []
    private var lastEngineOutput = EngineOutput()
    private var lastTransmissionOutput = TransmissionOutput()
    private var lastSurfaceMu: Double = 1.0
    private var activeFaults: [String] = []
    private var simulatedTime: Double = 0.0
    public private(set) var totalSubsteps: Int = 0

    private static let cornerCount = 4

    public init(config: VehicleConfig, condition: EngineCondition, startPosition: Vec2 = Vec2(0, 0), startHeading: Double = 0.0, terrain: @escaping (Double, Double) -> Double = { _, _ in 0.0 }, surface: @escaping (Double, Double) -> Double = { _, _ in 1.0 }) {
        self.config = config
        self.condition = condition
        self.engine = EngineSim(config: config.engineConfig)
        self.transmission = TransmissionSim(config: config.transmissionConfig)
        self.suspension = SuspensionRig(config: config.suspensionConfig)
        self.terrain = terrain
        self.surface = surface

        let ground = terrain(startPosition.x, startPosition.y)
        let startHeight = ground + config.suspensionConfig.staticRideHeight
        var initial = VehicleState(position: startPosition, heading: startHeading, bodyHeight: startHeight)
        initial.pitch = config.suspensionConfig.staticPitch
        initial.roll = config.suspensionConfig.staticRoll
        self.state = initial
        self.lastTires = (0..<VehicleRig.cornerCount).map { _ in TireOutput() }
        self.telemetry = Telemetry()
        self.telemetry.fuelCapacityL = condition.fuelCapacityL
        self.telemetry.oilCapacityL = condition.oilCapacityL
        self.telemetry.coolantCapacityL = condition.coolantCapacityL
        self.telemetry.suspensionStaticRideHeight = config.suspensionConfig.staticRideHeight
        self.telemetry.suspensionRestLength = config.suspensionConfig.corners.first?.restLength ?? 0.34
        refreshTelemetry(inputs: VehicleInputs())
    }

    public func reset(position: Vec2, heading: Double) {
        engine.reset()
        transmission.reset()
        suspension.reset()
        accumulator = 0.0
        simulatedTime = 0.0
        let ground = terrain(position.x, position.y)
        var fresh = VehicleState(position: position, heading: heading, bodyHeight: ground + config.suspensionConfig.staticRideHeight)
        fresh.pitch = config.suspensionConfig.staticPitch
        fresh.roll = config.suspensionConfig.staticRoll
        state = fresh
        lastTires = (0..<VehicleRig.cornerCount).map { _ in TireOutput() }
        refreshTelemetry(inputs: VehicleInputs())
    }

    // MARK: Gear control

    public var gear: Int { transmission.gear }
    public var speedMps: Double { state.vx }

    @discardableResult
    public func shiftUp() -> Bool {
        return transmission.shiftUp(vehicleSpeed: state.vx)
    }

    @discardableResult
    public func shiftDown() -> Bool {
        return transmission.shiftDown(vehicleSpeed: state.vx)
    }

    @discardableResult
    public func shiftToNeutral() -> Bool {
        return transmission.shift(to: 0, vehicleSpeed: state.vx)
    }

    // MARK: Frame update (fixed 120 Hz accumulator)

    /// Call once per rendered frame. Steps physics in fixed 1/120 s slices.
    public func update(dt: Double, inputs: VehicleInputs) {
        let frameDt = clamp(dt, 0.0, 0.25)
        accumulator += frameDt
        var steps = 0
        while accumulator >= PhysicsConstants.fixedTimeStep && steps < PhysicsConstants.maxStepsPerFrame {
            stepFixed(dt: PhysicsConstants.fixedTimeStep, inputs: inputs)
            accumulator -= PhysicsConstants.fixedTimeStep
            steps += 1
        }
        if steps >= PhysicsConstants.maxStepsPerFrame {
            accumulator = 0.0
        }
        refreshTelemetry(inputs: inputs)
    }

    /// One fixed physics step. Exposed for deterministic tests.
    public func stepFixed(dt: Double = PhysicsConstants.fixedTimeStep, inputs: VehicleInputs) {
        let dt = clamp(dt, 0.0005, 0.02)
        totalSubsteps += 1
        simulatedTime += dt

        let throttle = clamp01(inputs.throttle)
        let brake = clamp01(inputs.brake)
        let clutch = clamp01(inputs.clutch)
        let caps = config.suspensionConfig.corners
        guard caps.count == VehicleRig.cornerCount else { return }
        let profile = config.profile
        let mass = profile.massKg
        let gravity = PhysicsConstants.gravity
        let cgHeight = profile.cgHeight

        let cosH = cos(state.heading)
        let sinH = sin(state.heading)

        // --- steering angle (speed sensitive, smoothed)
        let speedAbs = abs(state.vx)
        let speedFactor = 1.0 / (1.0 + speedAbs * 0.035)
        let steerTarget = inputs.steer * maxSteerAngle * speedFactor
        let steerBase = moveTowards(state.wheelSteerAngles[0], steerTarget, maxSteerRate * dt)

        // --- aerodynamic downforce from current forward speed
        let downforceTotal = 0.5 * PhysicsConstants.airDensity * profile.downforceArea * state.vx * state.vx
        let frontShare = config.downforceFrontShare
        let downforce = [
            downforceTotal * frontShare * 0.5,
            downforceTotal * frontShare * 0.5,
            downforceTotal * (1.0 - frontShare) * 0.5,
            downforceTotal * (1.0 - frontShare) * 0.5
        ]

        // --- suspension (raycast under each wheel)
        let susp = suspension.step(
            bodyHeight: state.bodyHeight,
            pitch: state.pitch,
            roll: state.roll,
            heaveRate: state.heaveRate,
            pitchRate: state.pitchRate,
            rollRate: state.rollRate,
            bodyPosition: state.position,
            heading: state.heading,
            downforce: downforce,
            terrain: terrain
        )
        lastSuspension = susp

        // --- alignment pull and per-wheel toe from loose suspension bolts
        let alignmentBias = susp.alignmentSteerBias
        let steerFL = steerBase + alignmentBias + (susp.corners.count > 0 ? susp.corners[0].alignmentToe : 0.0)
        let steerFR = steerBase + alignmentBias + (susp.corners.count > 1 ? susp.corners[1].alignmentToe : 0.0)
        let steerRL = susp.corners.count > 2 ? susp.corners[2].alignmentToe : 0.0
        let steerRR = susp.corners.count > 3 ? susp.corners[3].alignmentToe : 0.0
        state.wheelSteerAngles = [steerFL, steerFR, steerRL, steerRR]

        // --- transmission + engine
        condition.airflow = clamp01(speedAbs / 22.0)
        let frontShareDrive = config.transmissionConfig.frontShare
        let rearShareDrive = config.transmissionConfig.rearShare
        let frontOmega = (state.wheelOmegas[0] + state.wheelOmegas[1]) * 0.5
        let rearOmega = (state.wheelOmegas[2] + state.wheelOmegas[3]) * 0.5
        let drivenOmega = frontShareDrive * frontOmega + rearShareDrive * rearOmega

        let engineInputs = EngineInputs(throttle: throttle, ignitionOn: inputs.ignitionOn, starterEngaged: inputs.starterEngaged)
        let frontAxleInertia = caps[0].wheelInertia + caps[1].wheelInertia
        let rearAxleInertia = caps[2].wheelInertia + caps[3].wheelInertia
        let drivenWheelInertia = frontShareDrive * frontAxleInertia + rearShareDrive * rearAxleInertia
        let transOut = transmission.step(dt: dt, engine: engine, inputs: engineInputs, clutchPedal: clutch, condition: condition, wheelAngularSpeed: drivenOmega, drivenWheelInertia: drivenWheelInertia)
        let engineOut = transOut.engine
        // Anti-stall rule: dumping the clutch in gear at low speed with no throttle bogs the
        // engine down and stalls it.
        if engine.running && transOut.gear != 0 && !transOut.shifting && transOut.clutchEngagement > 0.55 && throttle < 0.06 && abs(state.vx) < 2.0 && engine.rpm < config.engineConfig.idleRPM * 0.9 {
            engine.forceStall()
        }
        lastTransmissionOutput = transOut
        lastEngineOutput = engineOut
        condition.batteryCharge = engineOut.batteryCharge

        // --- per-wheel drive and brake torque
        let frontWheelTorque = transOut.frontTorqueNm * 0.5
        let rearWheelTorque = transOut.rearTorqueNm * 0.5
        let driveTorques = [frontWheelTorque, frontWheelTorque, rearWheelTorque, rearWheelTorque]
        let parkingBrakeTorque = inputs.parkingBrake ? 1800.0 : 0.0

        // --- tires and body forces
        var tireOutputs: [TireOutput] = []
        tireOutputs.reserveCapacity(VehicleRig.cornerCount)
        var sumFxBody = 0.0
        var sumFyBody = 0.0
        var yawMoment = 0.0
        var tireFxTotal = 0.0
        var tireFyTotal = 0.0
        var muSum = 0.0
        var squealMax = 0.0
        var worldPositions: [Vec2] = []

        for index in 0..<VehicleRig.cornerCount {
            let corner = caps[index]
            let steer = state.wheelSteerAngles[index]
            let cosS = cos(steer)
            let sinS = sin(steer)

            let localX = corner.mountX
            let localY = corner.mountY

            // Velocity of the wheel contact patch in the body frame.
            let patchVx = state.vx - state.yawRate * localY
            let patchVy = state.vy + state.yawRate * localX

            // Wheel frame (rotated by steering angle).
            let wheelVx = patchVx * cosS + patchVy * sinS
            let wheelVy = -patchVx * sinS + patchVy * cosS

            let worldX = state.position.x + localX * cosH - localY * sinH
            let worldY = state.position.y + localX * sinH + localY * cosH
            worldPositions.append(Vec2(worldX, worldY))

            let mu = clamp(surface(worldX, worldY), 0.25, 1.4)
            muSum += mu
            let load = index < susp.corners.count ? susp.corners[index].normalLoad : 0.0

            let brakeTorque = brake * corner.brakeTorqueMax + (corner.isFront ? 0.0 : parkingBrakeTorque)
            let tireInput = TireInput(
                wheelOmega: state.wheelOmegas[index],
                wheelRadius: corner.wheelRadius,
                vx: wheelVx,
                vy: wheelVy,
                normalLoad: load,
                surfaceMu: mu,
                driveTorque: driveTorques[index],
                brakeTorque: brakeTorque,
                parkingBrake: false,
                wheelInertia: corner.wheelInertia,
                dt: dt,
                peakSlipRatio: config.tireConfig.peakSlipRatio,
                peakSlipAngle: config.tireConfig.peakSlipAngle
            )
            let tireOut = TireModel.stepWheel(input: tireInput, config: config.tireConfig, surfaceMu: mu)
            tireOutputs.append(tireOut)
            state.wheelOmegas[index] = tireOut.wheelOmega
            squealMax = max(squealMax, tireOut.squeal)

            let fx = tireOut.forceLongitudinal
            let fy = tireOut.forceLateral
            let fxBody = fx * cosS - fy * sinS
            let fyBody = fx * sinS + fy * cosS
            sumFxBody += fxBody
            sumFyBody += fyBody
            tireFxTotal += fxBody
            tireFyTotal += fyBody
            yawMoment += localX * fyBody - localY * fxBody
        }
        lastTires = tireOutputs
        lastSurfaceMu = muSum / Double(VehicleRig.cornerCount)

        // --- aerodynamics: drag
        let dragCoefficient = 0.5 * PhysicsConstants.airDensity * profile.dragCoefficient * profile.frontalAreaM2
        let speedSquared = state.vx * state.vx
        let dragX = -dragCoefficient * state.vx * abs(state.vx)
        let dragY = -dragCoefficient * 0.6 * state.vy * abs(state.vy)
        _ = speedSquared

        // --- gravity along the terrain slope
        let probe = 0.9
        let aheadX = state.position.x + cosH * probe
        let aheadY = state.position.y + sinH * probe
        let behindX = state.position.x - cosH * probe
        let behindY = state.position.y - sinH * probe
        let slope = atan2(terrain(aheadX, aheadY) - terrain(behindX, behindY), probe * 2.0)
        let slopeForce = -mass * gravity * sin(slope)

        // --- body planar dynamics (semi-implicit Euler, body frame: x forward, y left)
        let totalFx = sumFxBody + dragX + slopeForce
        let totalFy = sumFyBody + dragY
        let vxDot = totalFx / mass + state.yawRate * state.vy
        let vyDot = totalFy / mass - state.yawRate * state.vx
        let yawDot = yawMoment / config.yawInertia

        state.vx += vxDot * dt
        state.vy += vyDot * dt
        state.yawRate += yawDot * dt

        // Low-speed stability: settle lateral motion and yaw when nearly stopped.
        if speedAbs < 0.35 {
            let settle = max(0.0, 1.0 - dt * 9.0)
            state.vy *= settle
            state.yawRate *= settle
        }
        // Absurd speed guard (keeps the model stable if a test drives off a cliff).
        state.vx = clamp(state.vx, -25.0, 95.0)

        let worldVx = state.vx * cosH - state.vy * sinH
        let worldVy = state.vx * sinH + state.vy * cosH
        state.position = Vec2(state.position.x + worldVx * dt, state.position.y + worldVy * dt)
        state.heading += state.yawRate * dt
        state.odometer += abs(state.vx) * dt

        // --- body vertical, pitch and roll dynamics (springs + dampers + ARB + downforce + inertia)
        // Extra body damping keeps the visual squat/dive/roll smooth with explicit integration.
        let rawHeaveAccel = (susp.suspensionVerticalForce - mass * gravity - susp.downforceTotal - 1500.0 * state.heaveRate) / mass
        let rawPitchAccel = (susp.pitchMoment + tireFxTotal * cgHeight - 6000.0 * state.pitchRate) / max(config.pitchInertia, 1.0)
        let rawRollAccel = (susp.rollMoment + tireFyTotal * cgHeight - 5000.0 * state.rollRate) / max(config.rollInertia, 1.0)
        let heaveAccel = clamp(rawHeaveAccel, -12.0, 12.0)
        let pitchAccel = clamp(rawPitchAccel, -8.0, 8.0)
        let rollAccel = clamp(rawRollAccel, -12.0, 12.0)

        state.heaveRate += heaveAccel * dt
        state.bodyHeight += state.heaveRate * dt
        state.pitchRate += pitchAccel * dt
        state.pitch += state.pitchRate * dt
        state.rollRate += rollAccel * dt
        state.roll += state.rollRate * dt

        // Soft body travel guard so the visual pose can never explode.
        let groundCenter = terrain(state.position.x, state.position.y)
        let staticHeight = groundCenter + config.suspensionConfig.staticRideHeight
        let minHeight = staticHeight - 0.14
        let maxHeight = staticHeight + 0.16
        if state.bodyHeight < minHeight {
            state.bodyHeight = minHeight
            if state.heaveRate < 0.0 { state.heaveRate = 0.0 }
        } else if state.bodyHeight > maxHeight {
            state.bodyHeight = maxHeight
            if state.heaveRate > 0.0 { state.heaveRate = 0.0 }
        }
        if state.pitch < -0.16 {
            state.pitch = -0.16
            if state.pitchRate < 0.0 { state.pitchRate = 0.0 }
        } else if state.pitch > 0.16 {
            state.pitch = 0.16
            if state.pitchRate > 0.0 { state.pitchRate = 0.0 }
        }
        if state.roll < -0.14 {
            state.roll = -0.14
            if state.rollRate < 0.0 { state.rollRate = 0.0 }
        } else if state.roll > 0.14 {
            state.roll = 0.14
            if state.rollRate > 0.0 { state.rollRate = 0.0 }
        }

        // --- wheel visual spin angles
        for index in 0..<VehicleRig.cornerCount {
            state.wheelSpinAngles[index] += state.wheelOmegas[index] * dt
            if state.wheelSpinAngles[index] > 2.0 * Double.pi * 1000.0 {
                state.wheelSpinAngles[index] -= 2.0 * Double.pi * 1000.0
            } else if state.wheelSpinAngles[index] < -2.0 * Double.pi * 1000.0 {
                state.wheelSpinAngles[index] += 2.0 * Double.pi * 1000.0
            }
        }

        // --- consumables: fuel burn, oil and coolant leaks tied to bolt tightness
        consumeFluids(dt: dt, inputs: inputs, engineOut: engineOut)

        // --- runtime faults
        activeFaults = makeActiveFaults(engineOut: engineOut, alignmentBias: alignmentBias)

        refreshTelemetry(inputs: inputs)
    }

    // MARK: Consumables

    private func consumeFluids(dt: Double, inputs: VehicleInputs, engineOut: EngineOutput) {
        let profile = config.profile
        let rpm = engineOut.rpm
        let throttle = clamp01(inputs.throttle)

        // Fuel: proportional to RPM and throttle while running.
        if engineOut.running {
            let loadFactor = 0.2 + 0.8 * throttle
            let fuelLps = config.fuelConsumptionFactor * profile.displacementL * max(rpm, profile.idleRPM) * loadFactor
            condition.fuelLiters = max(0.0, condition.fuelLiters - fuelLps * dt)
        }

        // Oil: leak from the oil pan when its bolts are loose. Missing pan drains fast.
        let oilPanTightness = clamp01(condition.oilPanTightness)
        let panLooseness = 1.0 - oilPanTightness
        var oilLossLps = 0.0
        if !condition.hasOilPan {
            oilLossLps += engineOut.running ? 0.035 : 0.004
        } else if panLooseness > 0.05 {
            let pressureFactor = 0.4 + (engineOut.running ? 0.8 + clamp01(rpm / 3500.0) : 0.0)
            oilLossLps += pow(panLooseness, 1.6) * 0.0040 * pressureFactor
        }
        if engineOut.running {
            oilLossLps += 2.0e-7 * rpm * (0.5 + throttle)
        }
        // Loose cylinder head bolts weep a little oil too.
        if condition.hasCylinderHead {
            let headLooseness = clamp01(1.0 - condition.headTightness)
            if headLooseness > 0.2 {
                oilLossLps += pow(headLooseness, 2.0) * 0.0006 * (engineOut.running ? 1.0 : 0.2)
            }
        }
        if condition.oilLiters > 0.0 {
            condition.oilLiters = max(0.0, condition.oilLiters - oilLossLps * dt)
        }

        // Coolant: leak from the radiator and head. Only flows when there is coolant.
        let radiatorTightness = clamp01(condition.radiatorTightness)
        let radiatorLooseness = 1.0 - radiatorTightness
        var coolantLossLps = 0.0
        if condition.hasRadiator && radiatorLooseness > 0.05 {
            let pressure = (engineOut.running ? 1.0 : 0.2) * (engineOut.coolantTempC > 95.0 ? 1.6 : 1.0)
            coolantLossLps += pow(radiatorLooseness, 1.6) * 0.0030 * pressure
        }
        if condition.hasCylinderHead {
            let headLooseness = clamp01(1.0 - condition.headTightness)
            if headLooseness > 0.2 {
                coolantLossLps += pow(headLooseness, 2.0) * 0.0015 * (engineOut.running ? 1.0 : 0.2)
            }
        }
        if condition.coolantLiters > 0.0 {
            condition.coolantLiters = max(0.0, condition.coolantLiters - coolantLossLps * dt)
        }
    }

    // MARK: Faults

    private func makeActiveFaults(engineOut: EngineOutput, alignmentBias: Double) -> [String] {
        var faults: [String] = []
        if engineOut.seized { faults.append("ENGINE SEIZED") }
        if engineOut.overheating { faults.append("OVERHEATING") }
        else if engineOut.overheatWarning { faults.append("COOLANT HOT") }
        if engineOut.misfireIntensity > 0.08 { faults.append("MISFIRE") }
        if !engineOut.oilPressureOk { faults.append("LOW OIL PRESSURE") }
        if engineOut.running && !condition.alternatorUsable { faults.append("NO CHARGING") }
        if condition.fuelFraction < 0.10 { faults.append("LOW FUEL") }
        if condition.fuelLiters < 0.02 { faults.append("NO FUEL") }
        if condition.coolantFraction < 0.20 && !engineOut.overheating { faults.append("LOW COOLANT") }
        if engineOut.limiterActive { faults.append("REV LIMITER") }
        if abs(alignmentBias) > 0.004 { faults.append("ALIGNMENT PULL") }
        if engineOut.running && engineOut.boostBar < 0.02 && condition.hasTurbo && !condition.boostUsable { faults.append("TURBO BLOCKED") }
        return faults
    }

    // MARK: Telemetry

    private func refreshTelemetry(inputs: VehicleInputs) {
        let cosH = cos(state.heading)
        let sinH = sin(state.heading)
        let worldVx = state.vx * cosH - state.vy * sinH
        let worldVy = state.vx * sinH + state.vy * cosH
        let ground = terrain(state.position.x, state.position.y)

        var t = Telemetry()
        t.time = simulatedTime
        t.position = state.position
        t.heading = state.heading
        t.velocityWorld = Vec2(worldVx, worldVy)
        t.speedMps = state.vx
        t.speedKmh = abs(state.vx) * 3.6
        t.rpm = engine.rpm
        t.gear = transmission.gear
        t.gearLabel = transmission.gearLabel
        t.engineRunning = engine.running
        t.stalled = lastEngineOutput.stalled || engine.lastStallForced
        t.starterCranking = lastEngineOutput.starterCranking
        t.limiterActive = lastEngineOutput.limiterActive
        t.clutchLocked = lastTransmissionOutput.clutchLocked
        t.clutchSlipRPM = lastTransmissionOutput.clutchSlipRPM
        t.shifting = lastTransmissionOutput.shifting
        t.throttle = clamp01(inputs.throttle)
        t.brake = clamp01(inputs.brake)
        t.clutch = clamp01(inputs.clutch)
        t.steerInput = clamp(inputs.steer, -1.0, 1.0)
        t.steerAngle = state.wheelSteerAngles.first ?? 0.0
        t.boostBar = lastEngineOutput.boostBar
        t.wheelLoads = lastSuspension.normalLoads
        t.slipAngles = lastTires.map { $0.slipAngle }
        t.slipRatios = lastTires.map { $0.slipRatio }
        t.wheelOmegas = state.wheelOmegas
        t.wheelCompressions = lastSuspension.compressions
        t.wheelAirborne = lastSuspension.airborneFlags
        t.wheelSteerAngles = state.wheelSteerAngles
        t.wheelSpinAngles = state.wheelSpinAngles
        t.wheelSqueal = lastTires.map { $0.squeal }
        t.tireSqueal = lastTires.map { $0.squeal }.max() ?? 0.0
        t.normalLoadTotal = lastSuspension.normalLoads.reduce(0.0, +)
        t.oilTempC = engine.oilTempC
        t.coolantTempC = engine.coolantTempC
        t.batteryCharge = condition.batteryCharge
        t.batteryVolts = 12.6 * condition.batteryCharge + (lastEngineOutput.alternatorAmps > 1.0 ? 1.6 : 0.0) - (lastEngineOutput.starterCranking ? 1.8 : 0.0)
        t.alternatorAmps = lastEngineOutput.alternatorAmps
        t.fuelLiters = condition.fuelLiters
        t.oilLiters = condition.oilLiters
        t.coolantLiters = condition.coolantLiters
        t.fuelCapacityL = condition.fuelCapacityL
        t.oilCapacityL = condition.oilCapacityL
        t.coolantCapacityL = condition.coolantCapacityL
        t.bodyHeight = state.bodyHeight
        t.heave = state.bodyHeight - (ground + config.suspensionConfig.staticRideHeight)
        t.bodyPitch = state.pitch
        t.bodyRoll = state.roll
        t.lateralG = state.yawRate * state.vx / PhysicsConstants.gravity + state.vy
        t.longitudinalG = 0.0
        t.yawRate = state.yawRate
        t.activeFaults = activeFaults
        t.misfireCount = lastEngineOutput.misfireCount
        t.misfirePulse = lastEngineOutput.misfirePulse
        t.powerLossFraction = lastEngineOutput.powerLossFraction
        t.alignmentPull = lastSuspension.alignmentSteerBias
        t.surfaceMu = lastSurfaceMu
        t.odometerM = state.odometer
        t.anyWheelAirborne = lastSuspension.anyAirborne
        t.overheatWarning = lastEngineOutput.overheatWarning
        t.overheating = lastEngineOutput.overheating
        t.oilPressureOk = lastEngineOutput.oilPressureOk
        t.fuelCut = lastEngineOutput.fuelCut
        t.engineSeized = lastEngineOutput.seized
        t.wheelWorldPositions = lastSuspension.corners.map { $0.wheelWorldPosition }
        t.suspensionStaticRideHeight = config.suspensionConfig.staticRideHeight
        t.suspensionRestLength = config.suspensionConfig.corners.first?.restLength ?? 0.34
        telemetry = t
    }
}
