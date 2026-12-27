import Foundation

/// Bridges saved garage state (installed parts, bolt tightness, fluids) to the
/// pure-Swift physics rig configuration and `EngineCondition`.
public struct VehicleBuild: Sendable {
    public var config: VehicleConfig
    public var condition: EngineCondition

    public init(profile: CarProfile, assembly: CarAssembly, catalog: PartCatalog = .shared) {
        func installed(_ requirement: PartID) -> InstalledPart? {
            return assembly.partSatisfying(requirement, catalog: catalog)
        }
        func has(_ requirement: PartID) -> Bool {
            return installed(requirement) != nil
        }
        func tightness(_ requirement: PartID) -> Double {
            return installed(requirement)?.minimumTightness ?? 0.0
        }

        let radiatorPart = installed(.radiator)
        let batteryPart = installed(.battery)
        let turboPart = installed(.turbocharger)
        let batteryUpgraded = batteryPart?.partID == .highTorqueBattery
        let batteryCapacityAh = profile.batteryCapacityAh * (batteryUpgraded ? 1.35 : 1.0)

        var condition = EngineCondition()
        condition.hasEngineBlock = has(.engineBlock)
        condition.hasCrankshaft = has(.crankshaft)
        condition.hasPistons = has(.pistons)
        condition.hasCylinderHead = has(.cylinderHead)
        condition.headTightness = tightness(.cylinderHead)
        condition.hasTimingBelt = has(.timingBelt)
        condition.timingBeltTightness = tightness(.timingBelt)
        condition.hasSparkPlugs = has(.sparkPlugsSet)
        condition.sparkPlugTightness = tightness(.sparkPlugsSet)
        condition.hasStarter = has(.starterMotor)
        condition.starterTightness = tightness(.starterMotor)
        condition.hasFlywheel = has(.flywheel)
        condition.hasFuelPump = has(.fuelPump)
        condition.hasOilPan = has(.oilPan)
        condition.oilPanTightness = tightness(.oilPan)
        condition.hasAlternator = has(.alternator)
        condition.alternatorTightness = tightness(.alternator)
        condition.hasSerpentineBelt = has(.serpentineBelt)
        condition.serpentineBeltTightness = tightness(.serpentineBelt)
        condition.hasRadiator = radiatorPart != nil
        condition.radiatorTightness = tightness(.radiator)
        condition.radiatorUpgraded = radiatorPart?.partID == .performanceRadiator
        condition.hasCoolingFan = has(.coolingFan)
        condition.hasIntakeManifold = has(.intakeManifold)
        condition.hasExhaustManifold = has(.exhaustManifold)
        condition.hasTurbo = turboPart != nil
        condition.turboUpgraded = turboPart?.partID == .stage2Turbo
        condition.hasBattery = batteryPart != nil
        condition.batteryTightness = tightness(.battery)

        condition.oilLiters = assembly.fluids.oilLiters
        condition.oilCapacityL = profile.oilCapacityL
        condition.coolantLiters = assembly.fluids.coolantLiters
        condition.coolantCapacityL = profile.coolantCapacityL
        condition.fuelLiters = assembly.fluids.fuelLiters
        condition.fuelCapacityL = profile.fuelCapacityL
        condition.batteryCharge = clamp01(assembly.fluids.batteryCharge)
        condition.batteryCapacityAh = batteryCapacityAh
        condition.baseMaxBoostBar = profile.maxBoostBar
        condition.turboGain = profile.turboGain

        let cornerTightness: [Double] = [
            tightness(.suspensionFL),
            tightness(.suspensionFR),
            tightness(.suspensionRL),
            tightness(.suspensionRR)
        ]

        self.condition = condition
        self.config = VehicleConfig(profile: profile, cornerTightness: cornerTightness, batteryCapacityAh: batteryCapacityAh)
    }

    /// Builds a rig at the given start pose with the given track terrain and surface samplers.
    public func makeRig(startPosition: Vec2, startHeading: Double, terrain: @escaping (Double, Double) -> Double, surface: @escaping (Double, Double) -> Double) -> VehicleRig {
        return VehicleRig(config: config, condition: condition, startPosition: startPosition, startHeading: startHeading, terrain: terrain, surface: surface)
    }
}
