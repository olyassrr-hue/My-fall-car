import Foundation

// MARK: - Torque curve

public struct TorqueCurve: Sendable {
    public let rpmPoints: [Double]
    public let torquePoints: [Double]

    public init(points: [TorquePoint]) {
        let sorted = points.sorted { $0.rpm < $1.rpm }
        self.rpmPoints = sorted.map { $0.rpm }
        self.torquePoints = sorted.map { $0.torqueNm }
    }

    /// Cubic Hermite lookup of wide-open-throttle torque at an engine speed.
    public func torque(at rpm: Double) -> Double {
        return max(0.0, Interpolation.hermite(x: rpm, xs: rpmPoints, ys: torquePoints))
    }

    public var peakTorque: Double {
        return torquePoints.max() ?? 0.0
    }
}

// MARK: - Engine condition (derived from installed parts and bolt tightness)

public struct EngineCondition: Equatable, Sendable {
    public var hasEngineBlock: Bool = false
    public var hasCrankshaft: Bool = false
    public var hasPistons: Bool = false
    public var hasCylinderHead: Bool = false
    public var headTightness: Double = 1.0
    public var hasTimingBelt: Bool = false
    public var timingBeltTightness: Double = 1.0
    public var hasSparkPlugs: Bool = false
    public var sparkPlugTightness: Double = 1.0
    public var hasStarter: Bool = false
    public var starterTightness: Double = 1.0
    public var hasFlywheel: Bool = false
    public var hasFuelPump: Bool = false
    public var hasOilPan: Bool = false
    public var oilPanTightness: Double = 1.0
    public var hasAlternator: Bool = false
    public var alternatorTightness: Double = 1.0
    public var hasSerpentineBelt: Bool = false
    public var serpentineBeltTightness: Double = 1.0
    public var hasRadiator: Bool = false
    public var radiatorTightness: Double = 1.0
    public var radiatorUpgraded: Bool = false
    public var hasCoolingFan: Bool = false
    public var hasIntakeManifold: Bool = false
    public var hasExhaustManifold: Bool = false
    public var hasTurbo: Bool = false
    public var turboUpgraded: Bool = false
    public var hasBattery: Bool = false
    public var batteryTightness: Double = 1.0

    public var oilLiters: Double = 0.0
    public var oilCapacityL: Double = 4.0
    public var coolantLiters: Double = 0.0
    public var coolantCapacityL: Double = 5.0
    public var fuelLiters: Double = 0.0
    public var fuelCapacityL: Double = 40.0
    public var batteryCharge: Double = 0.0
    public var batteryCapacityAh: Double = 45.0

    /// 0...1, set every physics step from vehicle speed. Drives radiator airflow.
    public var airflow: Double = 0.0
    public var baseMaxBoostBar: Double = 0.0
    public var turboGain: Double = 0.95

    public init() {}

    public var coreAssembled: Bool {
        return hasEngineBlock && hasCrankshaft && hasPistons && hasCylinderHead && hasTimingBelt && hasFlywheel
    }

    public var starterUsable: Bool {
        return hasStarter && starterTightness >= 0.99 && hasFlywheel
    }

    public var fuelPumpOk: Bool {
        return hasFuelPump
    }

    public var alternatorUsable: Bool {
        return hasAlternator && alternatorTightness >= 0.8 && hasSerpentineBelt && serpentineBeltTightness >= 0.5
    }

    /// True when the radiator is installed and its bolts hold enough to keep coolant in.
    public var radiatorUsable: Bool {
        return hasRadiator && radiatorTightness >= 0.25
    }

    public var radiatorCoolingFactor: Double {
        guard radiatorUsable else { return 0.0 }
        return radiatorUpgraded ? 1.30 : 1.0
    }

    public var boostUsable: Bool {
        return hasTurbo && hasExhaustManifold && hasOilPan
    }

    public var effectiveMaxBoostBar: Double {
        guard boostUsable else { return 0.0 }
        return baseMaxBoostBar * (turboUpgraded ? 1.30 : 1.0)
    }

    public var oilFraction: Double {
        guard oilCapacityL > 0 else { return 0.0 }
        return clamp01(oilLiters / oilCapacityL)
    }

    public var coolantFraction: Double {
        guard coolantCapacityL > 0 else { return 0.0 }
        return clamp01(coolantLiters / coolantCapacityL)
    }

    public var fuelFraction: Double {
        guard fuelCapacityL > 0 else { return 0.0 }
        return clamp01(fuelLiters / fuelCapacityL)
    }
}

// MARK: - Engine inputs / outputs

public struct EngineInputs: Equatable, Sendable {
    public var throttle: Double
    public var ignitionOn: Bool
    public var starterEngaged: Bool

    public init(throttle: Double = 0.0, ignitionOn: Bool = false, starterEngaged: Bool = false) {
        self.throttle = clamp01(throttle)
        self.ignitionOn = ignitionOn
        self.starterEngaged = starterEngaged
    }
}

public struct EngineOutput: Equatable, Sendable {
    public var rpm: Double = 0.0
    public var running: Bool = false
    public var netTorqueNm: Double = 0.0
    public var combustionTorqueNm: Double = 0.0
    public var powerLossFraction: Double = 0.0
    public var misfireIntensity: Double = 0.0
    public var misfireCount: Int = 0
    public var misfirePulse: Bool = false
    public var limiterActive: Bool = false
    public var limiterCutting: Bool = false
    public var stalled: Bool = false
    public var starterCranking: Bool = false
    public var boostBar: Double = 0.0
    public var alternatorAmps: Double = 0.0
    public var batteryCharge: Double = 0.0
    public var batteryChargeDeltaPerSecond: Double = 0.0
    public var coolantTempC: Double = PhysicsConstants.ambientTempC
    public var oilTempC: Double = PhysicsConstants.ambientTempC
    public var overheating: Bool = false
    public var overheatWarning: Bool = false
    public var seized: Bool = false
    public var oilPressureOk: Bool = true
    public var coolingActive: Bool = false
    public var fuelCut: Bool = false
}

// MARK: - Engine configuration

public struct EngineConfig: Sendable {
    public var torqueCurve: TorqueCurve
    public var idleRPM: Double = 850.0
    public var stallRPM: Double = 400.0
    public var startCatchRPM: Double = 380.0
    public var softLimiterRPM: Double = 5600.0
    public var hardLimiterRPM: Double = 5900.0
    public var flywheelInertia: Double = 0.16
    public var starterTorque: Double = 95.0
    public var displacementL: Double = 1.6
    public var cylinders: Int = 4
    public var idleGovernorGain: Double = 0.24
    public var maxIdleGovernorTorque: Double = 52.0
    public var limiterCutDuration: Double = 0.075
    public var hardLimiterCutMargin: Double = 200.0
    public var alternatorMaxAmps: Double = 70.0
    public var alternatorCutInRPM: Double = 1800.0
    public var batteryCapacityAh: Double = 45.0
    public var baseElectricalDrawAmps: Double = 9.0
    public var starterDrawAmps: Double = 55.0
    public var boostSpoolRate: Double = 6.0
    public var boostBlowOffRate: Double = 7.0
    public var normalCoolantTempC: Double = 90.0
    public var overheatWarningC: Double = 105.0
    public var overheatCriticalC: Double = 118.0
    public var seizeTempC: Double = 132.0
    public var coolantHeatCapacityJPerC: Double = 9000.0
    public var radiatorCoolingWPerK: Double = 520.0
    public var idleHeatW: Double = 6000.0
    public var maxHeatW: Double = 70000.0

    public init(torqueCurve: TorqueCurve) {
        self.torqueCurve = torqueCurve
    }
}

// MARK: - Engine simulation

/// Real-time engine model: flywheel inertia, torque curve, idle governor, stall, rev limiter,
/// alternator charging, overheating and misfire/power loss from loose or missing parts.
public final class EngineSim {
    public let config: EngineConfig

    public private(set) var rpm: Double = 0.0
    public private(set) var running: Bool = false
    public private(set) var coolantTempC: Double = PhysicsConstants.ambientTempC
    public private(set) var oilTempC: Double = PhysicsConstants.ambientTempC
    public private(set) var boostBar: Double = 0.0
    public private(set) var overheatSeized: Bool = false
    public private(set) var lastStallForced: Bool = false
    public private(set) var lastOutput: EngineOutput = EngineOutput()

    private var limiterCutTimer: Double = 0.0
    private var misfireAccumulator: Double = 0.0
    private var random: SeededRandom

    public init(config: EngineConfig, seed: UInt64 = 0xC0FFEE1234) {
        self.config = config
        self.random = SeededRandom(seed: seed)
    }

    public func reset() {
        rpm = 0.0
        running = false
        lastStallForced = false
        coolantTempC = PhysicsConstants.ambientTempC
        oilTempC = PhysicsConstants.ambientTempC
        boostBar = 0.0
        overheatSeized = false
        limiterCutTimer = 0.0
        misfireAccumulator = 0.0
        random = SeededRandom(seed: 0xC0FFEE1234)
        lastOutput = EngineOutput()
    }

    /// Used when the clutch locks: snap the engine speed to the gearbox input speed.
    public func syncRPM(_ newRPM: Double) {
        rpm = max(0.0, newRPM)
    }

    /// Kills combustion immediately (clutch dump stall). The flywheel keeps turning down.
    public func forceStall() {
        running = false
        lastStallForced = true
    }

    public var isRunning: Bool { running }
    public var limiterActive: Bool { rpm >= config.softLimiterRPM || limiterCutTimer > 0.0 }
    public var overheatWarning: Bool { coolantTempC > config.overheatWarningC }
    public var overheating: Bool { coolantTempC > config.overheatCriticalC }

    // MARK: Faults

    private struct FaultState {
        var powerLoss: Double
        var misfireIntensity: Double
        var oilPressureOk: Bool
        var sparkSeverity: Double
        var timingSeverity: Double
        var headSeverity: Double
    }

    private func faultState(_ condition: EngineCondition) -> FaultState {
        let oilFrac = condition.oilFraction
        let oilPressureOk = condition.hasOilPan && oilFrac > PhysicsConstants.minOilFractionForPressure
        let sparkSeverity = condition.hasSparkPlugs ? clamp01((0.90 - condition.sparkPlugTightness) / 0.90) : 1.0
        let timingSeverity = condition.hasTimingBelt ? clamp01((0.60 - condition.timingBeltTightness) / 0.60) : 1.0
        let headSeverity = condition.hasCylinderHead ? clamp01((0.70 - condition.headTightness) / 0.70) : 1.0

        let plugLoss = sparkSeverity * 0.34
        let oilLoss: Double
        if oilPressureOk {
            oilLoss = 0.0
        } else if !condition.hasOilPan || oilFrac <= 0.02 {
            oilLoss = 0.55
        } else {
            oilLoss = 0.30
        }
        let timingLoss = timingSeverity * 0.28
        let headLoss = headSeverity * 0.22
        let intakeLoss = condition.hasIntakeManifold ? 0.0 : 0.18
        let exhaustLoss = condition.hasExhaustManifold ? 0.0 : 0.22
        let overheatLimp = coolantTempC > config.overheatCriticalC ? 0.45 : 0.0

        let powerLoss = clamp(plugLoss + oilLoss + timingLoss + headLoss + intakeLoss + exhaustLoss + overheatLimp, 0.0, 0.94)
        let misfire = clamp01(sparkSeverity * 0.85 + timingSeverity * 0.8 + headSeverity * 0.7 + oilLoss * 0.6 + (coolantTempC > config.overheatCriticalC ? 0.25 : 0.0))
        return FaultState(powerLoss: powerLoss, misfireIntensity: misfire, oilPressureOk: oilPressureOk, sparkSeverity: sparkSeverity, timingSeverity: timingSeverity, headSeverity: headSeverity)
    }

    // MARK: Torque

    private struct TorqueBreakdown {
        var delivered: Double = 0.0
        var combustion: Double = 0.0
        var governor: Double = 0.0
        var friction: Double = 0.0
        var alternatorAmps: Double = 0.0
        var alternatorDrag: Double = 0.0
    }

    private func frictionTorque(rpm value: Double, engineTurning: Bool) -> Double {
        if engineTurning {
            return 9.0 + 0.0038 * value
        }
        return 12.0 + 0.006 * value
    }

    private func breakdown(atRPM value: Double, throttleInput: Double, running isRunning: Bool, starter: Bool, condition: EngineCondition, powerLoss: Double, limiterCutting: Bool, boost: Double) -> TorqueBreakdown {
        var result = TorqueBreakdown()
        let rpmValue = max(value, 0.0)

        var throttle = clamp01(throttleInput)
        if !isRunning {
            throttle = 0.0
        } else if rpmValue > config.softLimiterRPM && config.hardLimiterRPM > config.softLimiterRPM {
            throttle *= clamp01((config.hardLimiterRPM - rpmValue) / (config.hardLimiterRPM - config.softLimiterRPM))
        }
        if limiterCutting {
            throttle = 0.0
        }

        let friction = frictionTorque(rpm: rpmValue, engineTurning: isRunning || starter)
        result.friction = friction

        var combustion = 0.0
        if isRunning {
            let curveTorque = config.torqueCurve.torque(at: max(rpmValue, config.idleRPM * 0.5))
            let boostMultiplier = 1.0 + boost * condition.turboGain
            combustion = curveTorque * throttle * boostMultiplier * (1.0 - powerLoss)
        }
        result.combustion = combustion

        var governor = 0.0
        if isRunning && !limiterCutting && (throttleInput < 0.06 || rpmValue < config.idleRPM + 40.0) && rpmValue > config.stallRPM * 0.4 {
            let base = friction * 0.9 + 4.0 + (config.idleRPM - rpmValue) * config.idleGovernorGain
            governor = clamp(base, 0.0, config.maxIdleGovernorTorque) * (1.0 - min(powerLoss, 0.75))
        }
        result.governor = governor

        var amps = 0.0
        var drag = 0.0
        if isRunning && condition.alternatorUsable {
            let speedFactor = clamp(rpmValue / max(config.alternatorCutInRPM, 1.0), 0.35, 1.0)
            let beltSlip = condition.hasSerpentineBelt ? clamp01(condition.serpentineBeltTightness / 0.75) : 0.0
            amps = config.alternatorMaxAmps * speedFactor * beltSlip
            drag = 1.5 + amps * 0.05
        }
        result.alternatorAmps = amps
        result.alternatorDrag = drag
        result.delivered = combustion + governor - friction - drag
        return result
    }

    /// Non-mutating estimate of the crank torque delivered when the clutch is locked at `atRPM`.
    public func previewDeliveredTorque(inputs: EngineInputs, condition: EngineCondition, atRPM value: Double) -> Double {
        guard running else { return 0.0 }
        let faults = faultState(condition)
        var cutting = limiterCutTimer > 0.0
        if value >= config.hardLimiterRPM - config.hardLimiterCutMargin { cutting = true }
        let part = breakdown(atRPM: value, throttleInput: inputs.throttle, running: true, starter: false, condition: condition, powerLoss: faults.powerLoss, limiterCutting: cutting, boost: boostBar)
        return part.delivered
    }

    // MARK: Step

    @discardableResult
    public func step(dt rawDt: Double, inputs: EngineInputs, condition: EngineCondition, externalLoadTorque: Double = 0.0, reflectedInertia: Double = 0.0, lockRPM: Double? = nil) -> EngineOutput {
        let dt = clamp(rawDt, 0.0005, 0.05)
        lastStallForced = false
        let faults = faultState(condition)

        // --- rev limiter timers
        if limiterCutTimer > 0.0 {
            limiterCutTimer = max(0.0, limiterCutTimer - dt)
        }
        let cutRPM = max(config.softLimiterRPM, config.hardLimiterRPM - config.hardLimiterCutMargin)
        if running && rpm >= cutRPM && limiterCutTimer <= 0.0 {
            limiterCutTimer = config.limiterCutDuration
        }
        var limiterCutting = limiterCutTimer > 0.0

        // --- run state and cranking
        let fuelOk = condition.fuelPumpOk && condition.fuelLiters > 0.01 && condition.batteryCharge > 0.01
        let canCombust = condition.coreAssembled && fuelOk
        var becameStalled = false

        if overheatSeized {
            running = false
        }
        if running && !canCombust {
            running = false
            becameStalled = true
        }

        var starterCranking = false
        if !running && !overheatSeized {
            if inputs.ignitionOn && inputs.starterEngaged && condition.starterUsable && condition.batteryCharge > 0.05 && condition.coreAssembled {
                starterCranking = true
            }
        }

        // --- rev limiter and boost
        let torqueRPM: Double
        if let lock = lockRPM, running {
            torqueRPM = max(lock, 0.0)
        } else {
            torqueRPM = rpm
        }

        let boostTarget: Double
        if running && condition.boostUsable && !limiterCutting {
            let throttleForBoost = clamp01(inputs.throttle)
            boostTarget = throttleForBoost * condition.effectiveMaxBoostBar * smoothstep(1500.0, 3500.0, torqueRPM)
        } else {
            boostTarget = 0.0
        }
        if boostTarget > boostBar {
            let spool = config.boostSpoolRate * (0.35 + 0.65 * clamp01(torqueRPM / 4500.0))
            boostBar += (boostTarget - boostBar) * clamp01(dt * spool)
        } else {
            boostBar += (boostTarget - boostBar) * clamp01(dt * config.boostBlowOffRate)
        }
        boostBar = clamp(boostBar, 0.0, max(1.5, condition.effectiveMaxBoostBar * 1.2))

        let part = breakdown(atRPM: torqueRPM, throttleInput: inputs.throttle, running: running, starter: starterCranking, condition: condition, powerLoss: faults.powerLoss, limiterCutting: limiterCutting, boost: boostBar)

        let starterTorque: Double
        if starterCranking && !running {
            starterTorque = config.starterTorque * clamp(1.0 - rpm / 700.0, 0.35, 1.0)
        } else {
            starterTorque = 0.0
        }

        let loadTorque: Double
        if lockRPM != nil {
            loadTorque = 0.0
        } else {
            loadTorque = externalLoadTorque
        }
        let netTorque = part.delivered + starterTorque - loadTorque

        // --- integrate speed or hold lock
        var newRPM = rpm
        if let lock = lockRPM, running {
            newRPM = max(lock, 0.0)
            if newRPM < config.stallRPM {
                running = false
                becameStalled = true
            }
        } else {
            let inertia = max(config.flywheelInertia + reflectedInertia, 0.03)
            let omega = rpm * rpmToRadPerSec + (netTorque / inertia) * dt
            newRPM = max(0.0, omega * radPerSecToRPM)
            if running && newRPM < config.stallRPM {
                running = false
                becameStalled = true
            }
            if !running && newRPM < 8.0 && !starterCranking {
                newRPM = 0.0
            }
            if starterCranking && !running && newRPM >= config.startCatchRPM && canCombust {
                running = true
                becameStalled = false
            }
        }
        rpm = newRPM
        if running && rpm >= cutRPM && limiterCutTimer <= 0.0 {
            limiterCutTimer = config.limiterCutDuration
        }
        limiterCutting = limiterCutTimer > 0.0

        // --- misfire events
        var misfireCount = 0
        if running && faults.misfireIntensity > 0.001 {
            let loadFactor = 0.5 + 0.5 * clamp01(inputs.throttle)
            let rate = faults.misfireIntensity * loadFactor * Double(config.cylinders) * 7.0
            misfireAccumulator += rate * dt
            while misfireAccumulator >= 1.0 && misfireCount < 12 {
                misfireAccumulator -= 1.0
                misfireCount += 1
            }
            if misfireAccumulator > 12.0 { misfireAccumulator = 0.0 }
        } else if !running {
            misfireAccumulator = 0.0
        }

        // --- battery / alternator
        let drawAmps: Double
        if running {
            drawAmps = config.baseElectricalDrawAmps
        } else if inputs.ignitionOn {
            drawAmps = 2.5
        } else {
            drawAmps = 0.25
        }
        let starterDraw = starterCranking ? config.starterDrawAmps : 0.0
        let netBatteryAmps = part.alternatorAmps - drawAmps - starterDraw
        let capacityAmpSeconds = max(condition.batteryCapacityAh * 3600.0, 1.0)
        let chargeDeltaPerSecond = netBatteryAmps / capacityAmpSeconds
        let newCharge = clamp01(condition.batteryCharge + chargeDeltaPerSecond * dt)

        // --- temperatures
        let combustionFraction = running ? clamp01(part.combustion / max(config.torqueCurve.peakTorque * 1.8, 1.0)) : 0.0
        let heatW = running ? (config.idleHeatW + config.maxHeatW * combustionFraction) : 0.0
        let coolantFrac = condition.coolantFraction
        var coolingW = 0.0
        var coolingActive = false
        if condition.radiatorUsable && coolantFrac > 0.02 {
            coolingActive = true
            let fanFactor = condition.hasCoolingFan ? 1.0 : 0.15
            let airflowTotal = fanFactor + 2.4 * clamp01(condition.airflow)
            let thermostatDelta = max(0.0, coolantTempC - 82.0)
            coolingW = config.radiatorCoolingWPerK * condition.radiatorCoolingFactor * airflowTotal * thermostatDelta
        } else if running {
            // Cold air over the bare engine block removes a little heat.
            coolingW = max(0.0, coolantTempC - PhysicsConstants.ambientTempC) * 18.0
        }
        let heatCapacity = config.coolantHeatCapacityJPerC * (0.25 + 0.75 * coolantFrac)
        if running || coolingW > 0.0 {
            coolantTempC += (heatW - coolingW) * dt / max(heatCapacity, 1.0)
        }
        if !running {
            coolantTempC = moveTowards(coolantTempC, PhysicsConstants.ambientTempC, dt * 0.25)
        }
        coolantTempC = clamp(coolantTempC, PhysicsConstants.ambientTempC - 10.0, 160.0)

        let oilLowPenalty = faults.oilPressureOk ? 0.0 : 14.0
        let oilTarget = coolantTempC + 6.0 + 20.0 * combustionFraction + oilLowPenalty
        oilTempC += (oilTarget - oilTempC) * clamp01(dt * 0.045)
        if !running {
            oilTempC = moveTowards(oilTempC, PhysicsConstants.ambientTempC, dt * 0.08)
        }
        oilTempC = clamp(oilTempC, PhysicsConstants.ambientTempC - 10.0, 170.0)

        var seizedNow = false
        if coolantTempC >= config.seizeTempC && !overheatSeized {
            overheatSeized = true
            seizedNow = true
            running = false
            becameStalled = true
        }

        let output = EngineOutput(
            rpm: rpm,
            running: running,
            netTorqueNm: part.delivered + starterTorque,
            combustionTorqueNm: part.combustion,
            powerLossFraction: faults.powerLoss,
            misfireIntensity: faults.misfireIntensity,
            misfireCount: misfireCount,
            misfirePulse: misfireCount > 0,
            limiterActive: running && (rpm >= config.softLimiterRPM || limiterCutting),
            limiterCutting: limiterCutting,
            stalled: becameStalled,
            starterCranking: starterCranking,
            boostBar: boostBar,
            alternatorAmps: part.alternatorAmps,
            batteryCharge: newCharge,
            batteryChargeDeltaPerSecond: chargeDeltaPerSecond,
            coolantTempC: coolantTempC,
            oilTempC: oilTempC,
            overheating: coolantTempC > config.overheatCriticalC || overheatSeized,
            overheatWarning: coolantTempC > config.overheatWarningC,
            seized: seizedNow || overheatSeized,
            oilPressureOk: faults.oilPressureOk,
            coolingActive: coolingActive,
            fuelCut: limiterCutting || !fuelOk
        )
        lastOutput = output
        return output
    }
}
