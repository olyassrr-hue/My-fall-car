import Foundation

// MARK: - Transmission configuration

public struct TransmissionConfig: Sendable {
    /// Forward gear ratios. Index 0 is first gear.
    public var gearRatios: [Double]
    public var reverseGearRatio: Double
    public var finalDrive: Double
    public var drivetrainEfficiency: Double
    public var drivetrain: DrivetrainType
    public var awdFrontBias: Double
    public var clutchCapacityNm: Double
    /// Clutch pedal travel (0 = up, 1 = pressed to the floor) where the clutch starts to bite.
    public var clutchBiteStartPedal: Double = 0.28
    /// Clutch pedal travel where the clutch is fully disengaged.
    public var clutchBiteEndPedal: Double = 0.72
    public var lockWindowRPM: Double = 90.0
    public var shiftTime: Double = 0.22
    public var slipTorquePerRPM: Double = 0.55
    public var reverseMaxSpeed: Double = 2.5

    public init(gearRatios: [Double], reverseGearRatio: Double, finalDrive: Double, drivetrainEfficiency: Double, drivetrain: DrivetrainType, clutchCapacityNm: Double, awdFrontBias: Double = 0.45) {
        self.gearRatios = gearRatios
        self.reverseGearRatio = reverseGearRatio
        self.finalDrive = finalDrive
        self.drivetrainEfficiency = drivetrainEfficiency
        self.drivetrain = drivetrain
        self.awdFrontBias = awdFrontBias
        self.clutchCapacityNm = clutchCapacityNm
    }

    public var frontShare: Double {
        return drivetrain.frontBias(awdFrontBias: awdFrontBias)
    }

    public var rearShare: Double {
        return 1.0 - frontShare
    }
}

public struct TransmissionOutput: Equatable, Sendable {
    /// -1 = reverse, 0 = neutral, 1...N = forward gears.
    public var gear: Int = 0
    /// Signed ratio including the reverse sign. 0 in neutral or during a shift.
    public var gearRatio: Double = 0.0
    public var shifting: Bool = false
    public var clutchEngagement: Double = 1.0
    public var clutchLocked: Bool = false
    public var clutchSlipRPM: Double = 0.0
    public var clutchTorqueNm: Double = 0.0
    public var gearboxInputRPM: Double = 0.0
    public var wheelTorqueNm: Double = 0.0
    public var frontTorqueNm: Double = 0.0
    public var rearTorqueNm: Double = 0.0
    public var frontShare: Double = 0.0
    public var rearShare: Double = 0.0
    public var gearLabel: String = "N"
    public var engine: EngineOutput = EngineOutput()
}

// MARK: - Transmission simulation

/// Manual gearbox with clutch slip / bite point, gear ratios, final drive, reverse,
/// drivetrain loss and FWD / RWD / AWD torque split. Drives the EngineSim each step.
public final class TransmissionSim {
    public let config: TransmissionConfig
    public private(set) var gear: Int = 0
    public private(set) var shiftTimer: Double = 0.0
    public private(set) var clutchLocked: Bool = false
    public private(set) var clutchSlipRPM: Double = 0.0
    public private(set) var lastOutput: TransmissionOutput = TransmissionOutput()

    public init(config: TransmissionConfig) {
        self.config = config
    }

    public func reset() {
        gear = 0
        shiftTimer = 0.0
        clutchLocked = false
        clutchSlipRPM = 0.0
        lastOutput = TransmissionOutput()
    }

    public var gearCount: Int { config.gearRatios.count }
    public var isShifting: Bool { shiftTimer > 0.0 }

    public var gearLabel: String {
        if gear < 0 { return "R" }
        if gear == 0 { return "N" }
        return "\(gear)"
    }

    /// Signed gearbox ratio for a gear (-1 reverse, 0 neutral, 1...N forward).
    public func ratio(for targetGear: Int) -> Double {
        if targetGear < 0 { return config.reverseGearRatio }
        if targetGear == 0 { return 0.0 }
        guard targetGear <= config.gearRatios.count else { return 0.0 }
        return config.gearRatios[targetGear - 1]
    }

    public var currentRatio: Double { gear == 0 || isShifting ? 0.0 : ratio(for: gear) }

    /// Clutch engagement 0...1 from pedal travel (0 = up / engaged, 1 = floor / disengaged).
    public func clutchEngagement(pedal: Double) -> Double {
        let travel = 1.0 - clamp01(pedal)
        return smoothstep(config.clutchBiteStartPedal, config.clutchBiteEndPedal, travel)
    }

    /// Clutch torque passed for a given slip speed and torque capacity.
    public func slipTorque(slipRPM: Double, capacityNm: Double) -> Double {
        return clamp(slipRPM * config.slipTorquePerRPM, -capacityNm, capacityNm)
    }

    public func canShift(to newGear: Int, vehicleSpeed: Double) -> Bool {
        guard newGear >= -1 && newGear <= gearCount else { return false }
        if newGear == gear {
            return false
        }
        if newGear == -1 && vehicleSpeed > config.reverseMaxSpeed {
            return false
        }
        if gear == -1 && newGear >= 1 && vehicleSpeed < -config.reverseMaxSpeed {
            return false
        }
        if gear < 0 && newGear > 0 && vehicleSpeed < -config.reverseMaxSpeed {
            return false
        }
        return true
    }

    @discardableResult
    public func shift(to newGear: Int, vehicleSpeed: Double) -> Bool {
        guard canShift(to: newGear, vehicleSpeed: vehicleSpeed) else { return false }
        gear = newGear
        shiftTimer = config.shiftTime
        clutchLocked = false
        return true
    }

    @discardableResult
    public func shiftUp(vehicleSpeed: Double) -> Bool {
        let next = min(gearCount, gear + 1)
        return shift(to: next, vehicleSpeed: vehicleSpeed)
    }

    @discardableResult
    public func shiftDown(vehicleSpeed: Double) -> Bool {
        let next = max(-1, gear - 1)
        return shift(to: next, vehicleSpeed: vehicleSpeed)
    }

    /// Gearbox input speed (rpm) for the current gear at a given driven-wheel angular speed.
    public func gearboxInputRPM(wheelAngularSpeed: Double) -> Double {
        let activeRatio = currentRatio
        if activeRatio == 0.0 { return 0.0 }
        let omegaIn = wheelAngularSpeed * config.finalDrive * activeRatio
        return max(0.0, omegaIn * radPerSecToRPM)
    }

    /// One physics step: resolves the clutch, steps the engine and returns wheel torque.
    /// `wheelAngularSpeed` is the torque-weighted average angular speed of the driven wheels
    /// (positive when rolling forward, negative in reverse).
    @discardableResult
    public func step(dt rawDt: Double, engine: EngineSim, inputs: EngineInputs, clutchPedal: Double, condition: EngineCondition, wheelAngularSpeed: Double, drivenWheelInertia: Double = 0.0) -> TransmissionOutput {
        let dt = clamp(rawDt, 0.0005, 0.05)
        if shiftTimer > 0.0 {
            shiftTimer = max(0.0, shiftTimer - dt)
        }
        let shifting = shiftTimer > 0.0
        let activeRatio = shifting ? 0.0 : ratio(for: gear)
        let engagement = shifting ? 0.0 : clutchEngagement(pedal: clutchPedal)
        let capacity = config.clutchCapacityNm * engagement
        let omegaIn = wheelAngularSpeed * config.finalDrive * activeRatio
        let inputRPM = gear == 0 || shifting ? 0.0 : max(0.0, omegaIn * radPerSecToRPM)

        let engineRPM = engine.rpm
        let slip = engineRPM - inputRPM

        var locked = false
        var clutchTorque = 0.0
        var engineOutput: EngineOutput

        let canEngage = gear != 0 && !shifting && capacity > 1.0

        if canEngage && engine.running {
            let deliveredAtInput = engine.previewDeliveredTorque(inputs: inputs, condition: condition, atRPM: inputRPM)
            let holdable = abs(deliveredAtInput) <= capacity * 0.98
            let rpmMatch = abs(slip) < (clutchLocked ? config.lockWindowRPM * 3.0 : config.lockWindowRPM)
            let aboveStall = inputRPM > engine.config.stallRPM * (clutchLocked ? 0.85 : 0.95)
            if rpmMatch && aboveStall && holdable && engagement > 0.25 {
                locked = true
            }
        }

        if locked {
            engineOutput = engine.step(dt: dt, inputs: inputs, condition: condition, externalLoadTorque: 0.0, reflectedInertia: 0.0, lockRPM: inputRPM)
            if engineOutput.running && abs(engineOutput.netTorqueNm) <= capacity + 0.001 {
                clutchTorque = engineOutput.netTorqueNm
            } else {
                // Engine makes more torque than the clutch can hold: the clutch slips.
                clutchTorque = clamp(engineOutput.netTorqueNm, -capacity, capacity)
                locked = engineOutput.running && abs(engineOutput.netTorqueNm) <= capacity + 0.001
            }
        } else {
            if canEngage {
                var torque = slipTorque(slipRPM: slip, capacityNm: capacity)
                // Never overshoot the slip speed within one step: keeps the explicit
                // two-inertia clutch coupling stable at 120 Hz.
                let totalRatio = config.finalDrive * activeRatio
                if drivenWheelInertia > 0.0 && abs(totalRatio) > 1e-6 {
                    let reflected = drivenWheelInertia / (totalRatio * totalRatio)
                    let flywheel = engine.config.flywheelInertia
                    let effective = (reflected > 1e-9 && flywheel > 1e-9) ? (flywheel * reflected) / (flywheel + reflected) : 0.0
                    let convergence = slip * rpmToRadPerSec * effective / dt
                    if abs(convergence) < abs(torque) {
                        torque = convergence
                    }
                }
                clutchTorque = torque
            } else {
                clutchTorque = 0.0
            }
            engineOutput = engine.step(dt: dt, inputs: inputs, condition: condition, externalLoadTorque: clutchTorque, reflectedInertia: 0.0, lockRPM: nil)

            // Lock once the speeds line up and the engine torque fits inside the clutch capacity.
            let newSlip = engine.rpm - inputRPM
            if canEngage && engine.running && engagement > 0.4 && abs(newSlip) < config.lockWindowRPM && inputRPM > engine.config.stallRPM * 0.95 {
                let deliveredAtInput = engine.previewDeliveredTorque(inputs: inputs, condition: condition, atRPM: inputRPM)
                if abs(deliveredAtInput) < capacity * 0.98 && abs(clutchTorque) < capacity * 0.98 {
                    engine.syncRPM(inputRPM)
                    locked = true
                }
            }
        }

        if locked && !engineOutput.running {
            locked = false
        }

        clutchLocked = locked
        clutchSlipRPM = engine.rpm - inputRPM

        let wheelTorque = clutchTorque * activeRatio * config.finalDrive * config.drivetrainEfficiency
        let frontShare = config.frontShare
        let rearShare = config.rearShare
        let output = TransmissionOutput(
            gear: gear,
            gearRatio: activeRatio,
            shifting: shifting,
            clutchEngagement: engagement,
            clutchLocked: locked,
            clutchSlipRPM: clutchSlipRPM,
            clutchTorqueNm: clutchTorque,
            gearboxInputRPM: inputRPM,
            wheelTorqueNm: wheelTorque,
            frontTorqueNm: wheelTorque * frontShare,
            rearTorqueNm: wheelTorque * rearShare,
            frontShare: frontShare,
            rearShare: rearShare,
            gearLabel: gearLabel,
            engine: engineOutput
        )
        lastOutput = output
        return output
    }
}
