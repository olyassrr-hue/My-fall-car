import Foundation

// MARK: - Tire configuration

public struct TireConfig: Sendable {
    public var nominalMu: Double
    public var longitudinalB: Double
    public var longitudinalC: Double
    public var longitudinalE: Double
    public var lateralB: Double
    public var lateralC: Double
    public var lateralE: Double
    public var loadSensitivity: Double
    public var nominalLoadN: Double
    public var rollingResistance: Double

    public init(nominalMu: Double = 1.0, rollingResistance: Double = 0.014, nominalLoadN: Double = 3500.0) {
        self.nominalMu = nominalMu
        self.longitudinalB = 10.0
        self.longitudinalC = 1.9
        self.longitudinalE = 0.97
        self.lateralB = 14.0
        self.lateralC = 1.9
        self.lateralE = 0.97
        self.loadSensitivity = 0.10
        self.nominalLoadN = nominalLoadN
        self.rollingResistance = rollingResistance
    }

    /// Slip ratio where longitudinal grip peaks (about 0.11).
    public var peakSlipRatio: Double {
        return tan(Double.pi / (2.0 * longitudinalC)) / longitudinalB
    }

    /// Slip angle (radians) where lateral grip peaks (about 0.077 rad, 4.4 degrees).
    public var peakSlipAngle: Double {
        return tan(Double.pi / (2.0 * lateralC)) / lateralB
    }
}

public struct TireInput: Sendable {
    public var wheelOmega: Double
    public var wheelRadius: Double
    /// Wheel-frame forward velocity (m/s).
    public var vx: Double
    /// Wheel-frame lateral velocity (m/s), + = left.
    public var vy: Double
    public var normalLoad: Double
    public var surfaceMu: Double
    public var driveTorque: Double
    /// Non-negative brake torque magnitude (Nm).
    public var brakeTorque: Double
    public var parkingBrake: Bool
    public var wheelInertia: Double
    public var dt: Double
    public var peakSlipRatio: Double
    public var peakSlipAngle: Double

    public init(wheelOmega: Double, wheelRadius: Double, vx: Double, vy: Double, normalLoad: Double, surfaceMu: Double = 1.0, driveTorque: Double = 0.0, brakeTorque: Double = 0.0, parkingBrake: Bool = false, wheelInertia: Double = 1.2, dt: Double = PhysicsConstants.fixedTimeStep, peakSlipRatio: Double = 0.11, peakSlipAngle: Double = 0.077) {
        self.wheelOmega = wheelOmega
        self.wheelRadius = wheelRadius
        self.vx = vx
        self.vy = vy
        self.normalLoad = normalLoad
        self.surfaceMu = surfaceMu
        self.driveTorque = driveTorque
        self.brakeTorque = brakeTorque
        self.parkingBrake = parkingBrake
        self.wheelInertia = wheelInertia
        self.dt = dt
        self.peakSlipRatio = peakSlipRatio
        self.peakSlipAngle = peakSlipAngle
    }
}

public struct TireOutput: Equatable, Sendable {
    /// Wheel-frame longitudinal force (N), + = forward.
    public var forceLongitudinal: Double = 0.0
    /// Wheel-frame lateral force (N), + = left.
    public var forceLateral: Double = 0.0
    public var slipRatio: Double = 0.0
    public var slipAngle: Double = 0.0
    public var normalLoad: Double = 0.0
    public var wheelOmega: Double = 0.0
    public var wheelTorqueNet: Double = 0.0
    public var locked: Bool = false
    public var spinning: Bool = false
    /// Largest normalised slip relative to the grip peak (1.0 = at the limit).
    public var combinedSlip: Double = 0.0
    /// 0...1+ tire force used relative to the friction limit.
    public var gripUsage: Double = 0.0
    public var effectiveMu: Double = 0.0
    /// 0...1 value for squeal audio and haptics.
    public var squeal: Double = 0.0
}

// MARK: - Tire model

/// Simplified Pacejka magic formula for longitudinal slip ratio and lateral slip angle,
/// scaled by the live normal load on each tire (weight transfer under braking, acceleration
/// and cornering), surface grip and load sensitivity.
public enum TireModel {
    public static func magicFormula(slip: Double, B: Double, C: Double, D: Double, E: Double) -> Double {
        let bs = B * slip
        return D * sin(C * atan(bs - E * (bs - atan(bs))))
    }

    public static func effectiveMu(config: TireConfig, normalLoad: Double, surfaceMu: Double) -> Double {
        let load = max(0.0, normalLoad)
        let loadRatio = load / max(config.nominalLoadN, 1.0)
        let loadFactor = clamp(1.0 - config.loadSensitivity * (loadRatio - 1.0), 0.55, 1.15)
        return config.nominalMu * surfaceMu * loadFactor
    }

    public static func longitudinalForce(slipRatio: Double, normalLoad: Double, mu: Double, config: TireConfig) -> Double {
        return magicFormula(slip: slipRatio, B: config.longitudinalB, C: config.longitudinalC, D: mu * normalLoad, E: config.longitudinalE)
    }

    /// Lateral force for a slip angle (radians, + = wheel sliding left). Force opposes the slide.
    public static func lateralForce(slipAngle: Double, normalLoad: Double, mu: Double, config: TireConfig) -> Double {
        return -magicFormula(slip: slipAngle, B: config.lateralB, C: config.lateralC, D: mu * normalLoad, E: config.lateralE)
    }

    /// Combined-slip forces constrained to the friction circle.
    public static func combinedForces(slipRatio: Double, slipAngle: Double, normalLoad: Double, mu: Double, config: TireConfig) -> (fx: Double, fy: Double, gripUsage: Double) {
        let load = max(0.0, normalLoad)
        if load <= 0.0 { return (0.0, 0.0, 0.0) }
        let fx0 = longitudinalForce(slipRatio: slipRatio, normalLoad: load, mu: mu, config: config)
        let fy0 = lateralForce(slipAngle: slipAngle, normalLoad: load, mu: mu, config: config)
        let limit = max(mu * load, 1e-6)
        let magnitude = sqrt(fx0 * fx0 + fy0 * fy0)
        let scale = magnitude > limit ? limit / magnitude : 1.0
        return (fx0 * scale, fy0 * scale, magnitude / limit)
    }

    /// Advances one wheel: computes slip, Pacejka forces, then integrates wheel spin with
    /// drive torque, brake lockup and rolling resistance.
    public static func stepWheel(input: TireInput, config: TireConfig, surfaceMu: Double) -> TireOutput {
        let dt = clamp(input.dt, 0.0005, 0.05)
        let load = max(0.0, input.normalLoad)
        let inertia = max(input.wheelInertia, 0.05)

        var output = TireOutput()
        output.normalLoad = load
        output.wheelOmega = input.wheelOmega

        // Airborne wheel: free spin, no forces.
        if load <= 1.0 {
            var omega = input.wheelOmega + (input.driveTorque / inertia) * dt
            let brake = max(0.0, input.brakeTorque)
            if brake > 0.0 {
                let decel = (brake / inertia) * dt
                if abs(omega) <= decel { omega = 0.0 } else { omega -= signOf(omega) * decel }
            }
            output.wheelOmega = omega
            output.wheelTorqueNet = input.driveTorque
            output.slipRatio = clamp((omega * input.wheelRadius - input.vx) / PhysicsConstants.slipReferenceSpeed, -4.0, 4.0)
            output.locked = abs(omega) < 0.5 && abs(input.vx) > 1.5
            output.spinning = abs(omega * input.wheelRadius) > abs(input.vx) + 2.0
            output.combinedSlip = abs(output.slipRatio) / max(input.peakSlipRatio, 0.02)
            output.squeal = clamp01((output.combinedSlip - 1.1) / 3.0) * (output.locked ? 0.7 : 0.4)
            return output
        }

        let vRef = max(abs(input.vx), PhysicsConstants.slipReferenceSpeed)
        let slipRatio = clamp((input.wheelOmega * input.wheelRadius - input.vx) / vRef, -4.0, 4.0)
        let slipAngle = atan2(input.vy, vRef)
        let mu = effectiveMu(config: config, normalLoad: load, surfaceMu: surfaceMu)
        let forces = combinedForces(slipRatio: slipRatio, slipAngle: slipAngle, normalLoad: load, mu: mu, config: config)

        output.slipRatio = slipRatio
        output.slipAngle = slipAngle
        output.forceLongitudinal = forces.fx
        output.forceLateral = forces.fy
        output.gripUsage = forces.gripUsage
        output.effectiveMu = mu

        let tractionTorque = forces.fx * input.wheelRadius
        let driveAndTraction = input.driveTorque - tractionTorque
        let brake = max(0.0, input.brakeTorque) + (input.parkingBrake ? 2200.0 : 0.0)
        var omega = input.wheelOmega

        if abs(omega) < 0.05 {
            // Wheel is stopped. The brake holds it unless drive/traction beats the brake torque.
            if brake > 0.0 && abs(driveAndTraction) <= brake {
                omega = 0.0
            } else if brake > 0.0 {
                let excess = driveAndTraction - signOf(driveAndTraction) * brake
                omega = (excess / inertia) * dt
            } else {
                omega = (driveAndTraction / inertia) * dt
            }
        } else {
            let rolling = config.rollingResistance * load * input.wheelRadius * signOf(omega)
            var next = omega + ((driveAndTraction - rolling) / inertia) * dt
            let brakeDecel = (brake / inertia) * dt
            if brake > 0.0 && (abs(next) <= brakeDecel || signOf(next) != signOf(omega)) {
                // Brake reaches lock within this step.
                if abs(driveAndTraction) > brake {
                    next = ((driveAndTraction - signOf(driveAndTraction) * brake) / inertia) * dt
                } else {
                    next = 0.0
                }
            } else if brake > 0.0 {
                next -= signOf(omega) * brakeDecel
            } else if abs(next) < 0.02 && abs(driveAndTraction) < 1.0 {
                next = 0.0
            }
            omega = next
        }

        // A wheel that is stopped on a moving car is locked; the center is already sliding.
        if abs(omega) < 0.05 && brake > 0.0 && abs(driveAndTraction) <= brake {
            omega = 0.0
        }
        output.wheelOmega = omega
        output.wheelTorqueNet = driveAndTraction
        output.locked = abs(omega) < 0.5 && abs(input.vx) > 1.5 && brake > 50.0
        output.spinning = slipRatio > input.peakSlipRatio * 1.6 && input.driveTorque > 20.0
        let normalisedLongitudinal = abs(slipRatio) / max(input.peakSlipRatio, 0.02)
        let normalisedLateral = abs(slipAngle) / max(input.peakSlipAngle, 0.02)
        output.combinedSlip = max(normalisedLongitudinal, normalisedLateral)
        output.squeal = clamp01((output.combinedSlip - 1.15) / 2.2)
        return output
    }
}
