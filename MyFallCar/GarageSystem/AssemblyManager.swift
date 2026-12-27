import Foundation

// MARK: - Errors and results

public enum AssemblyError: Error, LocalizedError, Equatable {
    case alreadyInstalled(PartID)
    case slotOccupied(part: PartID, existing: PartID)
    case missingDependencies(part: PartID, missing: [PartID])
    case notInstalled(PartID)
    case blockingDependents(part: PartID, dependents: [PartID])
    case invalidBoltIndex(part: PartID, index: Int)
    case wrongTool(required: ToolSize, held: GarageTool?)
    case fluidBlocked(FluidType, reason: String)
    case tankFull(FluidType)
    case noFluidStock(FluidType)
    case batteryMissing
    case batteryFull
    case chargerUnavailable
    case unknownCar(CarID)

    public var errorDescription: String? {
        switch self {
        case .alreadyInstalled(let part):
            return "\(part.rawValue) is already installed"
        case .slotOccupied(let part, let existing):
            return "Cannot install \(part.rawValue): the slot already holds \(existing.rawValue)"
        case .missingDependencies(let part, let missing):
            return "Cannot install \(part.rawValue): install \(missing.map { $0.rawValue }.joined(separator: ", ")) first"
        case .notInstalled(let part):
            return "\(part.rawValue) is not installed"
        case .blockingDependents(let part, let dependents):
            return "Remove \(dependents.map { $0.rawValue }.joined(separator: ", ")) before removing \(part.rawValue)"
        case .invalidBoltIndex(let part, let index):
            return "No bolt \(index) on \(part.rawValue)"
        case .wrongTool(let required, let held):
            return "Wrong tool: this bolt needs \(required.displayName)\(held.map { ", you hold \($0.displayName)" } ?? "")"
        case .fluidBlocked(let fluid, let reason):
            return "Cannot pour \(fluid.displayName.lowercased()): \(reason)"
        case .tankFull(let fluid):
            return "\(fluid.displayName) is already full"
        case .noFluidStock(let fluid):
            return "No \(fluid.displayName.lowercased()) in stock. Buy more from the shop."
        case .batteryMissing:
            return "Install a battery first"
        case .batteryFull:
            return "Battery is already full"
        case .chargerUnavailable:
            return "Battery charger is not in the garage"
        case .unknownCar(let carID):
            return "Unknown car \(carID.rawValue)"
        }
    }
}

public struct BoltTurnResult: Equatable, Sendable {
    public var partID: PartID
    public var boltIndex: Int
    public var tool: ToolSize
    public var previousTightness: Double
    public var tightness: Double
    /// Signed wrench angle this turn (+ tighten, - loosen).
    public var angleDegrees: Double
    /// True on the turn that reaches 1.0 torque.
    public var reachedFullTorque: Bool
    public var isNowFullyTorqued: Bool
    public var changed: Bool
}

// MARK: - Assembly manager

/// Owns both cars' installed parts, bolt tightness and fluids.
/// Enforces part dependencies, slot exclusivity (base part vs. upgrade), bolt tool sizes,
/// fluid fill rules and battery charging.
public final class AssemblyManager {
    public let catalog: PartCatalog
    public private(set) var assets: [CarID: CarAssembly]

    /// One 15-degree ratchet click = 1/24 of the 0...1 tightness range.
    public let boltStep: Double = 1.0 / 24.0
    public let boltAngleDegrees: Double = 15.0
    public let maxBoltStepsPerCall: Int = 48

    public init(catalog: PartCatalog, assets: [CarID: CarAssembly]) {
        self.catalog = catalog
        self.assets = assets
    }

    public func assembly(for carID: CarID) -> CarAssembly {
        return assets[carID] ?? CarAssembly(carID: carID)
    }

    public func setAssembly(_ assembly: CarAssembly, for carID: CarID) {
        assets[carID] = assembly
    }

    public func normalizedTightness(for partID: PartID, tightness: [Double]) -> [Double] {
        let count = catalog.boltCount(for: partID)
        var result = [Double](repeating: 0.0, count: count)
        for index in 0..<min(count, tightness.count) {
            result[index] = clamp01(tightness[index])
        }
        return result
    }

    // MARK: Dependency queries

    public func missingDependencies(for partID: PartID, in carID: CarID) -> [PartID] {
        let assembly = self.assembly(for: carID)
        let definition = catalog.definition(for: partID)
        return definition.dependencies.filter { !assembly.isInstalled($0, catalog: catalog) }
    }

    /// Installed parts that must be removed before `partID` can come out.
    public func blockingDependents(of partID: PartID, in carID: CarID) -> [PartID] {
        let assembly = self.assembly(for: carID)
        var blockers: [PartID] = []
        for installed in assembly.installed where installed.partID != partID {
            let definition = catalog.definition(for: installed.partID)
            let depends = definition.dependencies.contains { requirement in
                catalog.provides(partID, requirement: requirement)
            }
            if depends {
                blockers.append(installed.partID)
            }
        }
        return blockers
    }

    public func canInstall(_ partID: PartID, into carID: CarID) -> Bool {
        let assembly = self.assembly(for: carID)
        if assembly.installed.contains(where: { $0.partID == partID }) { return false }
        let slot = catalog.canonicalID(partID)
        if assembly.partSatisfying(slot, catalog: catalog) != nil { return false }
        return missingDependencies(for: partID, in: carID).isEmpty
    }

    public func installedPart(_ partID: PartID, in carID: CarID) -> InstalledPart? {
        return assembly(for: carID).installed.first { $0.partID == partID }
    }

    public func boltTightness(carID: CarID, partID: PartID) -> [Double] {
        return installedPart(partID, in: carID)?.tightness ?? []
    }

    public func minBoltTightness(carID: CarID, requirement: PartID) -> Double {
        return assembly(for: carID).minimumTightness(of: requirement, catalog: catalog)
    }

    // MARK: Install / remove

    @discardableResult
    public func install(_ part: CarPart, into carID: CarID) throws -> CarPart {
        var assembly = self.assembly(for: carID)
        let partID = part.partID

        if assembly.installed.contains(where: { $0.partID == partID }) {
            throw AssemblyError.alreadyInstalled(partID)
        }
        let slot = catalog.canonicalID(partID)
        if let existing = assembly.partSatisfying(slot, catalog: catalog) {
            throw AssemblyError.slotOccupied(part: partID, existing: existing.partID)
        }
        let missing = missingDependencies(for: partID, in: carID)
        if !missing.isEmpty {
            throw AssemblyError.missingDependencies(part: partID, missing: missing)
        }

        let tightness = normalizedTightness(for: partID, tightness: part.tightness)
        let installed = InstalledPart(partID: partID, tightness: tightness)
        assembly.installed.append(installed)
        assets[carID] = assembly
        return CarPart(uid: part.uid, partID: partID, tightness: tightness)
    }

    @discardableResult
    public func remove(_ partID: PartID, from carID: CarID) throws -> CarPart {
        var assembly = self.assembly(for: carID)
        guard let index = assembly.installed.firstIndex(where: { $0.partID == partID }) else {
            throw AssemblyError.notInstalled(partID)
        }
        let blockers = blockingDependents(of: partID, in: carID)
        if !blockers.isEmpty {
            throw AssemblyError.blockingDependents(part: partID, dependents: blockers)
        }
        let removed = assembly.installed.remove(at: index)
        assets[carID] = assembly
        return CarPart(partID: removed.partID, tightness: removed.tightness)
    }

    // MARK: Bolts

    @discardableResult
    public func turnBolt(carID: CarID, partID: PartID, boltIndex: Int, tool: GarageTool, tighten: Bool = true, steps: Int = 1) throws -> BoltTurnResult {
        var assembly = self.assembly(for: carID)
        guard let installedIndex = assembly.installed.firstIndex(where: { $0.partID == partID }) else {
            throw AssemblyError.notInstalled(partID)
        }
        let definition = catalog.definition(for: partID)
        guard boltIndex >= 0 && boltIndex < definition.bolts.count else {
            throw AssemblyError.invalidBoltIndex(part: partID, index: boltIndex)
        }
        let bolt = definition.bolts[boltIndex]
        guard tool.wrenchSize == bolt.tool else {
            throw AssemblyError.wrongTool(required: bolt.tool, held: tool)
        }

        let count = max(1, min(steps, maxBoltStepsPerCall))
        let previous = assembly.installed[installedIndex].tightness.count > boltIndex ? clamp01(assembly.installed[installedIndex].tightness[boltIndex]) : 0.0
        var current = previous
        for _ in 0..<count {
            let next = current + (tighten ? boltStep : -boltStep)
            var clamped = clamp01(next)
            if clamped >= 1.0 - 1e-6 { clamped = 1.0 }
            if clamped <= 1e-6 { clamped = 0.0 }
            if clamped == current { break }
            current = clamped
        }
        assembly.installed[installedIndex].tightness = normalizedTightness(for: partID, tightness: assembly.installed[installedIndex].tightness)
        assembly.installed[installedIndex].tightness[boltIndex] = current
        assets[carID] = assembly

        return BoltTurnResult(
            partID: partID,
            boltIndex: boltIndex,
            tool: bolt.tool,
            previousTightness: previous,
            tightness: current,
            angleDegrees: (tighten ? 1.0 : -1.0) * boltAngleDegrees * Double(count),
            reachedFullTorque: previous < 0.999 && current >= 0.999,
            isNowFullyTorqued: current >= 0.999,
            changed: current != previous
        )
    }

    // MARK: Fluids and battery

    /// Pours up to `availableLiters` into the car. Returns the liters actually poured.
    @discardableResult
    public func fillFluid(carID: CarID, fluid: FluidType, availableLiters: Double, profile: CarProfile) throws -> Double {
        var assembly = self.assembly(for: carID)
        guard availableLiters > 0.0001 else { throw AssemblyError.noFluidStock(fluid) }

        switch fluid {
        case .oil:
            guard assembly.isInstalled(.oilPan, catalog: catalog) else {
                throw AssemblyError.fluidBlocked(.oil, reason: "install the oil pan first")
            }
        case .coolant:
            guard assembly.isInstalled(.radiator, catalog: catalog) else {
                throw AssemblyError.fluidBlocked(.coolant, reason: "install the radiator first")
            }
        case .fuel:
            break
        }

        let capacity = assembly.fluids.capacity(of: fluid, profile: profile)
        let current = assembly.fluids.liters(of: fluid)
        let space = capacity - current
        if space <= 0.0001 {
            throw AssemblyError.tankFull(fluid)
        }
        let poured = min(availableLiters, space)
        assembly.fluids.setLiters(current + poured, of: fluid)
        assets[carID] = assembly
        return poured
    }

    /// Charges the battery with the garage charger. Returns the new charge level.
    @discardableResult
    public func chargeBattery(carID: CarID, amount: Double = 0.25, hasCharger: Bool) throws -> Double {
        guard hasCharger else { throw AssemblyError.chargerUnavailable }
        var assembly = self.assembly(for: carID)
        guard assembly.isInstalled(.battery, catalog: catalog) else { throw AssemblyError.batteryMissing }
        if assembly.fluids.batteryCharge >= 0.999 {
            throw AssemblyError.batteryFull
        }
        let newCharge = clamp01(assembly.fluids.batteryCharge + max(0.0, amount))
        assembly.fluids.batteryCharge = newCharge
        assets[carID] = assembly
        return newCharge
    }

    /// Writes the consumables measured by VehicleRig back into the persisted assembly.
    public func syncFluids(carID: CarID, fuelLiters: Double, oilLiters: Double, coolantLiters: Double, batteryCharge: Double, profile: CarProfile) {
        var assembly = self.assembly(for: carID)
        assembly.fluids.fuelLiters = clamp(fuelLiters, 0.0, profile.fuelCapacityL)
        assembly.fluids.oilLiters = clamp(oilLiters, 0.0, profile.oilCapacityL)
        assembly.fluids.coolantLiters = clamp(coolantLiters, 0.0, profile.coolantCapacityL)
        assembly.fluids.batteryCharge = clamp01(batteryCharge)
        assets[carID] = assembly
    }

    public func updatePosition(carID: CarID, position: Vec2, heading: Double, parkedAtShop: Bool? = nil) {
        var assembly = self.assembly(for: carID)
        assembly.lastPosition = position
        assembly.lastHeading = heading
        if let parked = parkedAtShop {
            assembly.parkedAtShop = parked
        }
        assets[carID] = assembly
    }
}
