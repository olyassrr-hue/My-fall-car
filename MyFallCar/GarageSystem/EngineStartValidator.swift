import Foundation

// MARK: - Fault model

public enum FaultSeverity: String, Codable, CaseIterable, Sendable {
    case blocksStart
    case degradesPerformance
    case leaksFluid
    case rattles

    public var displayName: String {
        switch self {
        case .blocksStart: return "BLOCKS START"
        case .degradesPerformance: return "PERFORMANCE"
        case .leaksFluid: return "LEAK"
        case .rattles: return "RATTLE"
        }
    }

    public var order: Int {
        switch self {
        case .blocksStart: return 0
        case .degradesPerformance: return 1
        case .leaksFluid: return 2
        case .rattles: return 3
        }
    }
}

public struct Fault: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var severity: FaultSeverity
    public var partID: PartID?
    public var boltIndex: Int?
    public var message: String
    /// True when the car must not be driven with this fault (missing wheel, gearbox, etc.).
    public var blocksDriving: Bool

    public init(severity: FaultSeverity, message: String, partID: PartID? = nil, boltIndex: Int? = nil, blocksDriving: Bool = false) {
        self.id = "\(severity.rawValue)|\(partID?.rawValue ?? "car")|\(boltIndex.map(String.init) ?? "-")|\(message)"
        self.severity = severity
        self.partID = partID
        self.boltIndex = boltIndex
        self.message = message
        self.blocksDriving = blocksDriving
    }
}

public struct FaultReport: Equatable, Sendable {
    public var carID: CarID
    public var faults: [Fault]

    public init(carID: CarID, faults: [Fault]) {
        self.carID = carID
        self.faults = faults.sorted { lhs, rhs in
            if lhs.severity.order != rhs.severity.order { return lhs.severity.order < rhs.severity.order }
            return lhs.message < rhs.message
        }
    }

    public var canStart: Bool {
        return !faults.contains { $0.severity == .blocksStart }
    }

    public var canDrive: Bool {
        return canStart && !faults.contains { $0.blocksDriving }
    }

    public var blockingFaults: [Fault] {
        return faults.filter { $0.severity == .blocksStart }
    }

    public var drivingBlockers: [Fault] {
        return faults.filter { $0.blocksDriving && $0.severity != .blocksStart }
    }

    public func faults(with severity: FaultSeverity) -> [Fault] {
        return faults.filter { $0.severity == severity }
    }

    public var highestSeverity: FaultSeverity? {
        return faults.first?.severity
    }

    public var freeOfFaults: Bool {
        return faults.isEmpty
    }

    /// Short one-line state for the car switch button.
    public var statusText: String {
        if let first = blockingFaults.first {
            return first.message
        }
        if let first = drivingBlockers.first {
            return first.message
        }
        if let first = faults.first {
            if faults.count == 1 { return first.message }
            return "\(first.message) (+\(faults.count - 1) more)"
        }
        return "Ready"
    }

    /// Full text list for the garage drawer.
    public var summary: String {
        if faults.isEmpty { return "No faults. Ready to start." }
        return faults.map { "[\($0.severity.displayName)] \($0.message)" }.joined(separator: "\n")
    }
}

// MARK: - Engine start validator

/// Runs before cranking and before driving. Checks battery, starter, ignition parts, fuel,
/// fluids, cooling, charging, driveline, suspension and wheel bolts, then returns a
/// structured `FaultReport` with every missing or loose part and its severity.
public enum EngineStartValidator {
    public static func validate(carID: CarID, assembly: CarAssembly, profile: CarProfile, catalog: PartCatalog = .shared) -> FaultReport {
        var faults: [Fault] = []

        func installed(_ requirement: PartID) -> InstalledPart? {
            return assembly.partSatisfying(requirement, catalog: catalog)
        }
        func has(_ requirement: PartID) -> Bool {
            return installed(requirement) != nil
        }
        func minTightness(_ requirement: PartID) -> Double {
            return installed(requirement)?.minimumTightness ?? 0.0
        }
        func name(_ requirement: PartID) -> String {
            return catalog.definition(for: requirement).name
        }

        func add(_ severity: FaultSeverity, _ message: String, partID: PartID? = nil, boltIndex: Int? = nil, blocksDriving: Bool = false) {
            faults.append(Fault(severity: severity, message: message, partID: partID, boltIndex: boltIndex, blocksDriving: blocksDriving))
        }

        // MARK: Battery and electrical

        if !has(.battery) {
            add(.blocksStart, "Battery missing", partID: .battery)
        } else {
            if assembly.fluids.batteryCharge <= 0.15 {
                add(.blocksStart, "Battery charge is below 15% — charge the battery", partID: .battery)
            }
            let batteryTightness = minTightness(.battery)
            if batteryTightness < 0.5 {
                add(.blocksStart, "Battery bolts are loose — terminal connection is not reliable", partID: .battery)
            }
        }
        if !has(.alternator) {
            add(.degradesPerformance, "Alternator missing — battery will not charge while driving", partID: .alternator)
        }
        if !has(.serpentineBelt) {
            add(.degradesPerformance, "Serpentine belt missing — alternator will not charge", partID: .serpentineBelt)
        } else if minTightness(.serpentineBelt) < 0.75 {
            add(.degradesPerformance, "Serpentine belt loose — squeals and slips, weak charging", partID: .serpentineBelt)
        }

        // MARK: Engine core

        let coreParts: [PartID] = [.engineBlock, .crankshaft, .pistons, .cylinderHead, .timingBelt, .flywheel]
        for part in coreParts where !has(part) {
            add(.blocksStart, "\(name(part)) missing — engine cannot run", partID: part)
        }

        if has(.timingBelt) && minTightness(.timingBelt) < 0.6 {
            add(.degradesPerformance, "Timing belt loose — timing slips and power drops", partID: .timingBelt)
        }
        if has(.cylinderHead) && minTightness(.cylinderHead) < 0.7 {
            add(.degradesPerformance, "Cylinder head bolts loose — compression and coolant leak", partID: .cylinderHead)
        }

        // MARK: Starter

        if !has(.starterMotor) {
            add(.blocksStart, "Starter motor missing — nothing turns the engine", partID: .starterMotor)
        } else if minTightness(.starterMotor) < 0.99 {
            add(.blocksStart, "Starter motor is not bolted — it rattles and cannot crank", partID: .starterMotor)
        }

        // MARK: Spark plugs

        if !has(.sparkPlugsSet) {
            add(.blocksStart, "Spark plugs missing — no ignition", partID: .sparkPlugsSet)
        } else if minTightness(.sparkPlugsSet) < 0.9 {
            add(.degradesPerformance, "Spark plug loose — misfires and loses power", partID: .sparkPlugsSet)
            if minTightness(.sparkPlugsSet) < 0.5 {
                add(.rattles, "Spark plugs very loose — loud rattle under the coil pack", partID: .sparkPlugsSet)
            }
        }

        // MARK: Intake, exhaust, turbo

        if !has(.intakeManifold) {
            add(.degradesPerformance, "Intake manifold missing — low power", partID: .intakeManifold)
        }
        if !has(.exhaustManifold) {
            add(.degradesPerformance, "Exhaust manifold missing — low power", partID: .exhaustManifold)
        }
        if has(.turbocharger) && (!has(.exhaustManifold) || !has(.oilPan)) {
            add(.degradesPerformance, "Turbocharger cannot spool — it needs the exhaust manifold and oil pan", partID: .turbocharger)
        }

        // MARK: Fuel system

        if !has(.fuelPump) {
            add(.blocksStart, "Fuel pump missing — no fuel delivery", partID: .fuelPump)
        }
        if assembly.fluids.fuelLiters <= 0.02 {
            add(.blocksStart, "No fuel — fill the tank with a jerrycan", partID: .fuelPump)
        } else if assembly.fluids.fuelFraction(profile: profile) < 0.10 {
            add(.degradesPerformance, "Low fuel — refuel soon", partID: .fuelPump)
        }

        // MARK: Oil and cooling

        if !has(.oilPan) {
            add(.blocksStart, "Oil pan missing — no oil pressure", partID: .oilPan)
        } else if minTightness(.oilPan) < 0.99 {
            add(.leaksFluid, "Oil pan bolts loose — oil is leaking", partID: .oilPan)
        }
        let oilFraction = assembly.fluids.oilFraction(profile: profile)
        if oilFraction < 0.04 {
            add(.blocksStart, "No oil — engine would seize. Pour oil into the pan", partID: .oilPan)
        } else if oilFraction < 0.15 {
            add(.degradesPerformance, "Low oil — oil pressure will drop and power will fade", partID: .oilPan)
        }

        if !has(.radiator) {
            add(.degradesPerformance, "Radiator missing — engine will overheat", partID: .radiator)
        } else if minTightness(.radiator) < 0.99 {
            add(.leaksFluid, "Radiator bolts loose — coolant is leaking", partID: .radiator)
        }
        if !has(.coolingFan) {
            add(.degradesPerformance, "Cooling fan missing — engine overheats at low speed", partID: .coolingFan)
        }
        let coolantFraction = assembly.fluids.coolantFraction(profile: profile)
        if coolantFraction < 0.05 {
            add(.degradesPerformance, "No coolant — overheating and power loss will follow", partID: .radiator)
        } else if coolantFraction < 0.25 {
            add(.degradesPerformance, "Low coolant — high overheating risk", partID: .radiator)
        }

        // MARK: Driveline

        for requirement in profile.driveRequires where !has(requirement) {
            add(.degradesPerformance, "\(name(requirement)) missing — car cannot drive", partID: requirement, blocksDriving: true)
        }
        let drivetrainLoose: [(PartID, Double)] = [(.gearbox, 0.5), (.clutchKit, 0.5), (.driveshaft, 0.5), (.differential, 0.5)]
        for (part, threshold) in drivetrainLoose where has(part) && minTightness(part) < threshold {
            add(.rattles, "\(name(part)) bolts loose — driveline rattle", partID: part)
        }
        if has(.clutchKit) && minTightness(.clutchKit) < 0.8 {
            add(.degradesPerformance, "Clutch bolts loose — clutch slips under load", partID: .clutchKit)
        }

        // MARK: Suspension and wheels

        let cornerNames = ["front-left", "front-right", "rear-left", "rear-right"]
        for (index, corner) in PartID.suspensionCorners.enumerated() {
            let label = cornerNames[index]
            if !has(corner) {
                add(.degradesPerformance, "\(name(corner)) missing — car cannot drive", partID: corner, blocksDriving: true)
                continue
            }
            let tightness = minTightness(corner)
            if tightness < 0.85 {
                add(.degradesPerformance, "\(label.capitalized) coilover bolts loose — alignment pulls", partID: corner)
            }
        }
        for (index, wheel) in PartID.wheelCorners.enumerated() {
            let label = cornerNames[index]
            if !has(wheel) {
                add(.degradesPerformance, "\(name(wheel)) missing — car cannot drive", partID: wheel, blocksDriving: true)
                continue
            }
            let tightness = minTightness(wheel)
            if tightness < 0.3 {
                add(.degradesPerformance, "\(label.capitalized) wheel is about to fall off — tighten the lug nuts", partID: wheel, blocksDriving: true)
            } else if tightness < 0.8 {
                add(.degradesPerformance, "\(label.capitalized) lug nuts loose — wheel wobble", partID: wheel)
            }
        }

        // MARK: Generic loose-bolt rattle pass for every installed part

        for installedPart in assembly.installed {
            let definition = catalog.definition(for: installedPart.partID)
            let count = min(definition.bolts.count, installedPart.tightness.count)
            for index in 0..<count where installedPart.tightness[index] < 0.5 {
                // Skip parts that already have a dedicated loose-bolt fault above.
                if installedPart.partID == .sparkPlugsSet { continue }
                if installedPart.partID == .oilPan || installedPart.partID == .radiator { continue }
                if installedPart.partID == .starterMotor && installedPart.tightness[index] < 0.99 { continue }
                add(.rattles, "\(definition.name) bolt \(index + 1) is loose — rattles under load", partID: installedPart.partID, boltIndex: index)
            }
        }

        return FaultReport(carID: carID, faults: faults)
    }
}

// MARK: - Convenience helpers

public extension FluidState {
    func oilFraction(profile: CarProfile) -> Double {
        guard profile.oilCapacityL > 0 else { return 0.0 }
        return clamp01(oilLiters / profile.oilCapacityL)
    }

    func coolantFraction(profile: CarProfile) -> Double {
        guard profile.coolantCapacityL > 0 else { return 0.0 }
        return clamp01(coolantLiters / profile.coolantCapacityL)
    }

    func fuelFraction(profile: CarProfile) -> Double {
        guard profile.fuelCapacityL > 0 else { return 0.0 }
        return clamp01(fuelLiters / profile.fuelCapacityL)
    }
}
