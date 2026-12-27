import Foundation

// MARK: - Suspension configuration

public struct SuspensionCornerConfig: Sendable {
    public var index: Int
    public var name: String
    public var isFront: Bool
    public var isLeft: Bool
    /// Mount position relative to the centre of gravity. +x forward, +y left.
    public var mountX: Double
    public var mountY: Double
    public var springRate: Double
    public var damping: Double
    public var restLength: Double
    public var wheelRadius: Double
    public var maxTravel: Double
    public var wheelInertia: Double
    public var brakeTorqueMax: Double
    public var staticCompression: Double
    public var staticMountHeight: Double
    public var boltTightness: Double = 1.0
}

public struct SuspensionConfig: Sendable {
    /// Corners ordered FL, FR, RL, RR.
    public var corners: [SuspensionCornerConfig]
    public var arbRateFront: Double
    public var arbRateRear: Double
    public var staticRideHeight: Double
    public var staticPitch: Double
    public var staticRoll: Double
    public var bumpStopRate: Double = 3.0

    public init(corners: [SuspensionCornerConfig], arbRateFront: Double, arbRateRear: Double, staticRideHeight: Double, staticPitch: Double, staticRoll: Double) {
        self.corners = corners
        self.arbRateFront = arbRateFront
        self.arbRateRear = arbRateRear
        self.staticRideHeight = staticRideHeight
        self.staticPitch = staticPitch
        self.staticRoll = staticRoll
    }

    /// Builds spring rates from the car profile: each corner is sized so the car sits at
    /// `staticDeflection` under its own weight, then dampers are sized from `dampingRatio`.
    public static func make(profile: CarProfile, cornerTightness: [Double] = [1.0, 1.0, 1.0, 1.0]) -> SuspensionConfig {
        let weight = profile.massKg * PhysicsConstants.gravity
        let frontShare = clamp(profile.frontWeightDistribution, 0.30, 0.70)
        let frontCornerLoad = weight * frontShare * 0.5
        let rearCornerLoad = weight * (1.0 - frontShare) * 0.5
        let deflection = max(profile.staticDeflection, 0.02)
        let frontRate = frontCornerLoad / deflection
        let rearRate = rearCornerLoad / deflection
        let frontDamping = 2.0 * profile.dampingRatio * sqrt(frontRate * max(frontCornerLoad / PhysicsConstants.gravity, 1.0))
        let rearDamping = 2.0 * profile.dampingRatio * sqrt(rearRate * max(rearCornerLoad / PhysicsConstants.gravity, 1.0))

        let frontAxleDistance = profile.wheelbase * (1.0 - frontShare)
        let rearAxleDistance = profile.wheelbase - frontAxleDistance
        let halfTrack = profile.trackWidth * 0.5
        let rest = profile.restLength
        let radius = profile.wheelRadius
        let maxTravel = max(0.16, deflection * 2.0)
        let wheelInertia = 1.20

        let definitions: [(String, Bool, Bool, Double, Double, Double, Double, Double, Double, Double)] = [
            ("FL", true, true, frontAxleDistance, halfTrack, frontRate, frontDamping, frontCornerLoad, profile.brakeTorqueFrontNm, cornerTightness.count > 0 ? cornerTightness[0] : 1.0),
            ("FR", true, false, frontAxleDistance, -halfTrack, frontRate, frontDamping, frontCornerLoad, profile.brakeTorqueFrontNm, cornerTightness.count > 1 ? cornerTightness[1] : 1.0),
            ("RL", false, true, -rearAxleDistance, halfTrack, rearRate, rearDamping, rearCornerLoad, profile.brakeTorqueRearNm, cornerTightness.count > 2 ? cornerTightness[2] : 1.0),
            ("RR", false, false, -rearAxleDistance, -halfTrack, rearRate, rearDamping, rearCornerLoad, profile.brakeTorqueRearNm, cornerTightness.count > 3 ? cornerTightness[3] : 1.0)
        ]

        var corners: [SuspensionCornerConfig] = []
        for (index, entry) in definitions.enumerated() {
            let load = entry.7
            let rate = entry.5
            let compression = load / rate
            let mountHeight = radius + rest - compression
            corners.append(SuspensionCornerConfig(
                index: index,
                name: entry.0,
                isFront: entry.1,
                isLeft: entry.2,
                mountX: entry.3,
                mountY: entry.4,
                springRate: rate,
                damping: entry.6,
                restLength: rest,
                wheelRadius: radius,
                maxTravel: maxTravel,
                wheelInertia: wheelInertia,
                brakeTorqueMax: entry.8,
                staticCompression: compression,
                staticMountHeight: mountHeight,
                boltTightness: entry.9
            ))
        }

        let frontAverage = (corners[0].staticMountHeight + corners[1].staticMountHeight) * 0.5
        let rearAverage = (corners[2].staticMountHeight + corners[3].staticMountHeight) * 0.5
        let leftAverage = (corners[0].staticMountHeight + corners[2].staticMountHeight) * 0.5
        let rightAverage = (corners[1].staticMountHeight + corners[3].staticMountHeight) * 0.5
        let staticPitch = (frontAverage - rearAverage) / max(profile.wheelbase, 0.1)
        let staticRoll = (leftAverage - rightAverage) / max(profile.trackWidth, 0.1)
        let rideHeight = (corners[0].staticMountHeight + corners[1].staticMountHeight + corners[2].staticMountHeight + corners[3].staticMountHeight) * 0.25

        return SuspensionConfig(corners: corners, arbRateFront: profile.arbRateFront, arbRateRear: profile.arbRateRear, staticRideHeight: rideHeight, staticPitch: staticPitch, staticRoll: staticRoll)
    }
}

// MARK: - Suspension outputs

public struct SuspensionCornerOutput: Equatable, Sendable {
    public var compression: Double = 0.0
    public var compressionVelocity: Double = 0.0
    public var springForce: Double = 0.0
    public var damperForce: Double = 0.0
    public var arbForce: Double = 0.0
    public var bumpStopForce: Double = 0.0
    public var normalLoad: Double = 0.0
    public var airborne: Bool = false
    public var groundHeight: Double = 0.0
    public var mountWorldHeight: Double = 0.0
    public var wheelWorldPosition: Vec2 = Vec2(0, 0)
    public var alignmentToe: Double = 0.0
    public var looseness: Double = 0.0
}

public struct SuspensionOutput: Equatable, Sendable {
    public var corners: [SuspensionCornerOutput] = []
    /// Sum of spring + damper + ARB forces at the mounts (upward on the body, before downforce).
    public var suspensionVerticalForce: Double = 0.0
    public var downforceTotal: Double = 0.0
    /// Spring/ARB moments at the mounts (+ pitch = nose up, + roll = left side up).
    public var pitchMoment: Double = 0.0
    public var rollMoment: Double = 0.0
    /// Constant steering pull (radians, + = left) caused by loose suspension bolts.
    public var alignmentSteerBias: Double = 0.0
    public var anyAirborne: Bool = false

    public var normalLoads: [Double] { corners.map { $0.normalLoad } }
    public var compressions: [Double] { corners.map { $0.compression } }
    public var airborneFlags: [Bool] { corners.map { $0.airborne } }
    public var alignmentToes: [Double] { corners.map { $0.alignmentToe } }
}

// MARK: - Suspension rig

/// Four-corner raycast suspension. Each corner probes the ground under its wheel,
/// computes compression, spring force (F = -k * x, returned upward), damper force
/// (F = -c * v), anti-roll bar transfer between left and right, and alignment pull
/// from loose suspension bolts.
public final class SuspensionRig {
    public let config: SuspensionConfig
    public private(set) var lastOutput: SuspensionOutput = SuspensionOutput()

    public init(config: SuspensionConfig) {
        self.config = config
    }

    public func reset() {
        lastOutput = SuspensionOutput()
    }

    /// - Parameters:
    ///   - bodyHeight: world height of the centre of gravity.
    ///   - pitch: body pitch in radians, + = nose up.
    ///   - roll: body roll in radians, + = left side up.
    ///   - bodyPosition: world planar position (x forward, y left at heading 0).
    ///   - heading: yaw in radians, + = left (counter-clockwise).
    ///   - downforce: aerodynamic downforce per corner in newtons (FL, FR, RL, RR).
    ///   - terrain: ground height sampler in world coordinates.
    public func step(bodyHeight: Double, pitch: Double, roll: Double, heaveRate: Double, pitchRate: Double, rollRate: Double, bodyPosition: Vec2, heading: Double, downforce: [Double], terrain: (Double, Double) -> Double) -> SuspensionOutput {
        let count = config.corners.count
        var outputs: [SuspensionCornerOutput] = []
        outputs.reserveCapacity(count)

        let cosH = cos(heading)
        let sinH = sin(heading)

        for corner in config.corners {
            var output = SuspensionCornerOutput()
            let mountHeight = bodyHeight + pitch * corner.mountX + roll * corner.mountY
            let mountVelocity = heaveRate + pitchRate * corner.mountX + rollRate * corner.mountY

            let localX = corner.mountX
            let localY = corner.mountY
            let wheelX = bodyPosition.x + localX * cosH - localY * sinH
            let wheelY = bodyPosition.y + localX * sinH + localY * cosH
            let ground = terrain(wheelX, wheelY)

            let rawCompression = ground + corner.wheelRadius + corner.restLength - mountHeight
            let airborne = rawCompression <= 0.0
            let compression = airborne ? 0.0 : rawCompression
            let bump = max(0.0, compression - corner.maxTravel)

            let springForce = corner.springRate * compression
            let bumpForce = bump * corner.springRate * config.bumpStopRate
            let damperForce = airborne ? 0.0 : corner.damping * mountVelocity

            output.compression = compression
            output.compressionVelocity = mountVelocity
            output.springForce = springForce
            output.damperForce = damperForce
            output.bumpStopForce = bumpForce
            output.airborne = airborne
            output.groundHeight = ground
            output.mountWorldHeight = mountHeight
            output.wheelWorldPosition = Vec2(wheelX, wheelY)

            let looseness = clamp01((0.85 - corner.boltTightness) / 0.85)
            output.looseness = looseness
            if corner.isFront {
                output.alignmentToe = looseness * 0.035 * (corner.isLeft ? 1.0 : -1.0)
            } else {
                output.alignmentToe = looseness * 0.020 * (corner.isLeft ? -1.0 : 1.0)
            }
            outputs.append(output)
        }

        // Anti-roll bar transfer, per axle (left minus right compression).
        if count == 4 {
            let frontTransfer = config.arbRateFront * (outputs[0].compression - outputs[1].compression)
            outputs[0].arbForce += frontTransfer
            outputs[1].arbForce -= frontTransfer
            let rearTransfer = config.arbRateRear * (outputs[2].compression - outputs[3].compression)
            outputs[2].arbForce += rearTransfer
            outputs[3].arbForce -= rearTransfer
        }

        var totalSuspensionForce = 0.0
        var totalDownforce = 0.0
        var pitchMoment = 0.0
        var rollMoment = 0.0

        for index in 0..<count {
            let corner = config.corners[index]
            let cornerDownforce = index < downforce.count ? max(0.0, downforce[index]) : 0.0
            let bodyForce = outputs[index].springForce + outputs[index].damperForce + outputs[index].arbForce + outputs[index].bumpStopForce
            let load = max(0.0, bodyForce + cornerDownforce)
            outputs[index].normalLoad = outputs[index].airborne ? cornerDownforce : load

            totalSuspensionForce += bodyForce
            totalDownforce += cornerDownforce
            pitchMoment += bodyForce * corner.mountX - cornerDownforce * corner.mountX
            rollMoment += bodyForce * corner.mountY - cornerDownforce * corner.mountY
        }

        let frontBias = ((outputs.count > 0 ? outputs[0].alignmentToe : 0.0) + (outputs.count > 1 ? outputs[1].alignmentToe : 0.0)) * 0.5
        let rearBias = ((outputs.count > 2 ? outputs[2].alignmentToe : 0.0) + (outputs.count > 3 ? outputs[3].alignmentToe : 0.0)) * 0.5
        let alignmentBias = frontBias + rearBias * 0.6

        let anyAirborne = outputs.contains { $0.airborne }
        let result = SuspensionOutput(
            corners: outputs,
            suspensionVerticalForce: totalSuspensionForce,
            downforceTotal: totalDownforce,
            pitchMoment: pitchMoment,
            rollMoment: rollMoment,
            alignmentSteerBias: alignmentBias,
            anyAirborne: anyAirborne
        )
        lastOutput = result
        return result
    }
}
